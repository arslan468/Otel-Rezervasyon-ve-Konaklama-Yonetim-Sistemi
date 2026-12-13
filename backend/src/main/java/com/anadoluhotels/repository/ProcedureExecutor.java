package com.anadoluhotels.repository;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Types;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.regex.Pattern;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.dao.DataAccessException;
import org.springframework.jdbc.core.ConnectionCallback;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.RowMapper;
import org.springframework.stereotype.Component;

/**
 * Stored procedure çağrılarının TEK kapısı: "kim yapıyor" bilgisini veritabanına taşır,
 * hataları API koduna çevirir.
 *
 * NE YAPAR (her çağrıda, AYNI veritabanı bağlantısında, sırayla):
 *   1) EXEC sp_set_session_context 'actor_user_id' = <giriş yapan kullanıcı>, 'source' = 'API' (zamanlanmış işte 'JOB')
 *      -> V004 audit trigger'ları (tr_reservations_audit, tr_payments_audit) bu değerleri okuyup
 *         audit_logs.actor_user_id ve source sütunlarına yazar ("işlemi kim yaptı?").
 *   2) İşin kendisi: ör. EXEC dbo.usp_find_available_rooms @HotelId = ?, ...
 *   3) finally: iki değer de NULL'a çekilir.
 *
 * NEDEN 3. ADIM ŞART? Bağlantılar havuzdan (HikariCP) gelir ve iş bitince kapanmaz, havuza döner.
 * Temizlenmezse bir sonraki istek (başka bir kullanıcı) aynı bağlantıyı alır ve audit log'a
 * ÖNCEKİ kullanıcının id'si yazılırdı. finally bloğu hata olsa da çalışır.
 * NEDEN SESSION_CONTEXT YETKİ İÇİN KULLANILMIYOR? Yalnızca audit kaynağıdır; asıl yetki kontrolü
 * procedure'e açık parametre olarak giden @ActorUserId ile fn_actor_can_act'ta yapılır
 * (docs/project-contract.md bölüm 8.2 "Yetki ve actor").
 *
 * GÜVENLİK: Procedure ve parametre adları SQL metnine yazıldığı için yalnızca beklenen biçimdeki
 * adlar kabul edilir (dbo.usp_... / dbo.fn_..., harf-rakam-alt çizgi). DEĞERLER her zaman "?"
 * parametresiyle bağlanır; kullanıcı girdisi SQL metnine hiç girmez (SQL injection yok).
 *
 * BAĞLANTILAR: SqlErrorTranslator, V004 audit trigger'ları, CatalogQueryRepository (müsaitlik),
 * 10.–11. gün rezervasyon/ödeme/check-in servisleri, ProcedureExecutorTest.
 */
@Component
public class ProcedureExecutor {

    private static final Logger log = LoggerFactory.getLogger(ProcedureExecutor.class);

    private static final Pattern PROC_NAME = Pattern.compile("dbo\\.(usp|fn)_[a-z0-9_]+");
    private static final Pattern PARAM_NAME = Pattern.compile("[A-Za-z][A-Za-z0-9]*");

    static final String SET_CONTEXT = "EXEC sp_set_session_context @key = N'actor_user_id', @value = ?; "
            + "EXEC sp_set_session_context @key = N'source', @value = ?;";
    static final String CLEAR_CONTEXT = "EXEC sp_set_session_context @key = N'actor_user_id', @value = NULL; "
            + "EXEC sp_set_session_context @key = N'source', @value = NULL;";

    /** audit_logs.source değerleri (V002 CK_audit_logs_source). */
    public static final String SOURCE_API = "API";
    public static final String SOURCE_JOB = "JOB";

    private final JdbcTemplate jdbc;
    private final SqlErrorTranslator translator;

    public ProcedureExecutor(JdbcTemplate jdbc, SqlErrorTranslator translator) {
        this.jdbc = jdbc;
        this.translator = translator;
    }

    /**
     * Bağlantı düzeyinde iş: actor ayarlanır, iş yapılır, actor temizlenir. Hatalar çevrilir.
     * @param actorUserId giriş yapan kullanıcı (public uç noktalarda null)
     */
    public <T> T run(Integer actorUserId, ConnectionCallback<T> work) {
        return run(actorUserId, SOURCE_API, work);
    }

    /**
     * Kaynağı belirtilen sürüm. source audit_logs.source sütununa yazılır ve CK_audit_logs_source
     * kısıtına uymalıdır: 'API' (HTTP isteği) veya 'JOB' (zamanlanmış iş, ör. ReservationExpiryJob).
     * Böylece "bu rezervasyonu kim EXPIRED yaptı?" sorusunun cevabı audit'te "JOB" olarak görünür.
     */
    public <T> T run(Integer actorUserId, String source, ConnectionCallback<T> work) {
        if (!SOURCE_API.equals(source) && !SOURCE_JOB.equals(source)) {
            throw new IllegalArgumentException("Geçersiz kaynak: " + source);
        }
        try {
            return jdbc.execute((ConnectionCallback<T>) con -> {
                setContext(con, actorUserId, source);
                try {
                    return work.doInConnection(con);
                } finally {
                    clearContext(con);
                }
            });
        } catch (DataAccessException ex) {
            throw translator.translate(ex);
        }
    }

    /**
     * Sonuç kümesi döndüren procedure çağrısı: EXEC dbo.proc @A = ?, @B = ? ...
     * @param params parametre adı (@ olmadan) -> değer; LinkedHashMap sırası korunur.
     */
    public <T> List<T> queryProcedure(Integer actorUserId, String procedure, LinkedHashMap<String, Object> params,
                                      RowMapper<T> mapper) {
        return queryProcedure(actorUserId, SOURCE_API, procedure, params, mapper);
    }

    /** Kaynağı belirtilen sürüm (zamanlanmış işler SOURCE_JOB ile çağırır). */
    public <T> List<T> queryProcedure(Integer actorUserId, String source, String procedure,
                                      LinkedHashMap<String, Object> params, RowMapper<T> mapper) {
        String sql = buildExec(procedure, params);
        return run(actorUserId, source, con -> {
            try (PreparedStatement ps = con.prepareStatement(sql)) {
                int i = 1;
                for (Object value : params.values()) {
                    ps.setObject(i++, value);
                }
                List<T> rows = new ArrayList<>();
                // execute + getResultSet: procedure önce "satır sayısı" mesajı da dönebilir (NOCOUNT
                // açık olsa da); ilk SONUÇ KÜMESİNE kadar ilerlenir.
                boolean hasResult = ps.execute();
                while (!hasResult && ps.getUpdateCount() != -1) {
                    hasResult = ps.getMoreResults();
                }
                if (hasResult) {
                    try (ResultSet rs = ps.getResultSet()) {
                        int rowNum = 0;
                        while (rs.next()) {
                            rows.add(mapper.mapRow(rs, rowNum++));
                        }
                    }
                }
                return rows;
            }
        });
    }

    /**
     * BİRDEN FAZLA sonuç kümesi döndüren procedure çağrısı (ör. V009 usp_report_period: özet,
     * oda tipine göre tahsilat, en çok kullanılan hizmetler = 3 ayrı SELECT).
     *
     * NASIL? JDBC'de tek execute() birden çok sonuç döndürebilir; getMoreResults() bir sonrakine geçer.
     * Arada gelen "satır sayısı" sonuçları (update count) atlanır. i. sonuç kümesi mappers.get(i) ile
     * okunur; procedure beklenenden az küme döndürürse eksik olanlar boş liste olur.
     * @return her sonuç kümesi için bir liste, mappers ile aynı sırada
     */
    public List<List<?>> queryProcedureSets(Integer actorUserId, String procedure, LinkedHashMap<String, Object> params,
                                            List<RowMapper<?>> mappers) {
        String sql = buildExec(procedure, params);
        return run(actorUserId, con -> {
            try (PreparedStatement ps = con.prepareStatement(sql)) {
                int i = 1;
                for (Object value : params.values()) {
                    ps.setObject(i++, value);
                }
                List<List<?>> sets = new ArrayList<>();
                boolean hasResult = ps.execute();
                while (sets.size() < mappers.size()) {
                    if (hasResult) {
                        RowMapper<?> mapper = mappers.get(sets.size());
                        List<Object> rows = new ArrayList<>();
                        try (ResultSet rs = ps.getResultSet()) {
                            int rowNum = 0;
                            while (rs.next()) {
                                rows.add(mapper.mapRow(rs, rowNum++));
                            }
                        }
                        sets.add(rows);
                    } else if (ps.getUpdateCount() == -1) {
                        break;   // ne sonuç kümesi ne satır sayısı: sonuçların sonu
                    }
                    hasResult = ps.getMoreResults();
                }
                while (sets.size() < mappers.size()) {
                    sets.add(List.of());
                }
                return sets;
            }
        });
    }

    /** "EXEC dbo.usp_x @A = ?, @B = ?" metnini üretir; adları doğrular. Paket içi: testte kontrol edilir. */
    static String buildExec(String procedure, Map<String, Object> params) {
        if (!PROC_NAME.matcher(procedure).matches()) {
            throw new IllegalArgumentException("Geçersiz procedure adı: " + procedure);
        }
        StringBuilder sb = new StringBuilder("EXEC ").append(procedure);
        String sep = " ";
        for (String name : params.keySet()) {
            if (!PARAM_NAME.matcher(name).matches()) {
                throw new IllegalArgumentException("Geçersiz parametre adı: " + name);
            }
            sb.append(sep).append('@').append(name).append(" = ?");
            sep = ", ";
        }
        return sb.toString();
    }

    private static void setContext(Connection con, Integer actorUserId, String source) throws SQLException {
        try (PreparedStatement ps = con.prepareStatement(SET_CONTEXT)) {
            if (actorUserId == null) {
                ps.setNull(1, Types.INTEGER);   // anonim istek (public uç nokta): actor NULL
            } else {
                ps.setInt(1, actorUserId);
            }
            ps.setString(2, source);
            ps.execute();
        }
    }

    private static void clearContext(Connection con) {
        try (PreparedStatement ps = con.prepareStatement(CLEAR_CONTEXT)) {
            ps.execute();
        } catch (SQLException ex) {
            // Asıl hatayı gizlememek için burada fırlatmıyoruz; bağlantı bozuksa havuz zaten atar.
            log.warn("SESSION_CONTEXT temizlenemedi: {}", ex.getMessage());
        }
    }
}
