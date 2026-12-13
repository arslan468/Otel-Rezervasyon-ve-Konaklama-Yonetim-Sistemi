package com.anadoluhotels.repository;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.Mockito.inOrder;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Types;
import java.util.LinkedHashMap;
import java.util.List;

import javax.sql.DataSource;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.mockito.InOrder;
import org.springframework.jdbc.core.JdbcTemplate;

import com.anadoluhotels.common.DomainException;

/**
 * ProcedureExecutor birim testi (sahte JDBC bağlantısı ile; veritabanı yok).
 *
 * NE TEST EDER:
 *   1) Sıra: önce SESSION_CONTEXT ayarlanır, sonra procedure çalışır, sonra context temizlenir —
 *      hepsi AYNI bağlantıda.
 *   2) Procedure hata verse bile temizleme yapılır (finally) ve hata API koduna çevrilir:
 *      havuza dönen bağlantıda önceki kullanıcının actor id'si kalmaz.
 *   3) Anonim çağrıda actor SQL NULL olarak bağlanır.
 *   4) Procedure / parametre adı doğrulaması: "dbo.usp_x; DROP TABLE ..." gibi metin reddedilir.
 * BAĞLANTILAR: ProcedureExecutor, SqlErrorTranslator, V004 audit trigger'ları.
 */
class ProcedureExecutorTest {

    private final DataSource dataSource = mock(DataSource.class);
    private final Connection connection = mock(Connection.class);
    private final PreparedStatement setPs = mock(PreparedStatement.class);
    private final PreparedStatement procPs = mock(PreparedStatement.class);
    private final PreparedStatement clearPs = mock(PreparedStatement.class);
    private final ResultSet rs = mock(ResultSet.class);
    private ProcedureExecutor executor;

    private static final String PROC_SQL = "EXEC dbo.usp_find_available_rooms @HotelId = ?, @PartySize = ?";

    @BeforeEach
    void setUp() throws SQLException {
        when(dataSource.getConnection()).thenReturn(connection);
        when(connection.prepareStatement(ProcedureExecutor.SET_CONTEXT)).thenReturn(setPs);
        when(connection.prepareStatement(ProcedureExecutor.CLEAR_CONTEXT)).thenReturn(clearPs);
        when(connection.prepareStatement(PROC_SQL)).thenReturn(procPs);
        executor = new ProcedureExecutor(new JdbcTemplate(dataSource), new SqlErrorTranslator());
    }

    private static LinkedHashMap<String, Object> params() {
        LinkedHashMap<String, Object> p = new LinkedHashMap<>();
        p.put("HotelId", 1);
        p.put("PartySize", 2);
        return p;
    }

    @Test
    void setsContextRunsProcedureAndClears() throws SQLException {
        when(procPs.execute()).thenReturn(true);
        when(procPs.getResultSet()).thenReturn(rs);
        when(rs.next()).thenReturn(true, true, false);
        when(rs.getInt("room_id")).thenReturn(10, 11);

        List<Integer> rooms = executor.queryProcedure(42, "dbo.usp_find_available_rooms", params(),
                (r, i) -> r.getInt("room_id"));

        assertThat(rooms).containsExactly(10, 11);
        InOrder order = inOrder(setPs, procPs, clearPs);
        order.verify(setPs).setInt(1, 42);      // actor = giriş yapan kullanıcı
        order.verify(setPs).setString(2, "API"); // kaynak: HTTP isteği
        order.verify(setPs).execute();
        order.verify(procPs).setObject(1, 1);   // @HotelId
        order.verify(procPs).setObject(2, 2);   // @PartySize
        order.verify(procPs).execute();
        order.verify(clearPs).execute();        // en sonda temizlik
    }

    @Test
    void clearsContextEvenWhenProcedureFails() throws SQLException {
        when(procPs.execute()).thenThrow(new SQLException("Seçilen tarihler için uygun oda kalmadı.", "S0001", 51001));

        assertThatThrownBy(() -> executor.queryProcedure(42, "dbo.usp_find_available_rooms", params(), (r, i) -> 1))
                .isInstanceOf(DomainException.class)
                .hasFieldOrPropertyWithValue("code", "ROOM_UNAVAILABLE");
        verify(clearPs).execute();
    }

    @Test
    void anonymousActorIsSqlNull() throws SQLException {
        when(procPs.execute()).thenReturn(false);
        when(procPs.getUpdateCount()).thenReturn(-1);
        executor.queryProcedure(null, "dbo.usp_find_available_rooms", params(), (r, i) -> 1);
        verify(setPs).setNull(1, Types.INTEGER);
    }

    @Test
    void buildExecValidatesNames() {
        assertThat(ProcedureExecutor.buildExec("dbo.usp_find_available_rooms", params())).isEqualTo(PROC_SQL);
        assertThatThrownBy(() -> ProcedureExecutor.buildExec("dbo.usp_x; DROP TABLE dbo.users", params()))
                .isInstanceOf(IllegalArgumentException.class);
        LinkedHashMap<String, Object> bad = new LinkedHashMap<>();
        bad.put("HotelId = 1; --", 1);
        assertThatThrownBy(() -> ProcedureExecutor.buildExec("dbo.usp_find_available_rooms", bad))
                .isInstanceOf(IllegalArgumentException.class);
    }

    /**
     * Çoklu sonuç kümesi (usp_report_period gibi): araya giren "satır sayısı" sonucu atlanır,
     * her küme kendi eşleyicisiyle okunur; procedure eksik küme döndürürse boş liste eklenir.
     */
    @Test
    void readsMultipleResultSetsAndSkipsUpdateCounts() throws SQLException {
        ResultSet second = mock(ResultSet.class);
        // execute: 1. küme; getMoreResults: önce satır sayısı (false), sonra 2. küme (true), sonra son (false)
        when(procPs.execute()).thenReturn(true);
        when(procPs.getResultSet()).thenReturn(rs, second);
        when(procPs.getMoreResults()).thenReturn(false, true, false);
        when(procPs.getUpdateCount()).thenReturn(3, -1);
        when(rs.next()).thenReturn(true, false);
        when(rs.getInt("a")).thenReturn(7);
        when(second.next()).thenReturn(true, true, false);
        when(second.getString("b")).thenReturn("x", "y");

        List<List<?>> sets = executor.queryProcedureSets(42, "dbo.usp_find_available_rooms", params(),
                List.of((r, i) -> r.getInt("a"), (r, i) -> r.getString("b"), (r, i) -> r.getString("c")));

        assertThat(sets).hasSize(3);
        assertThat(sets.get(0)).isEqualTo(List.of(7));
        assertThat(sets.get(1)).isEqualTo(List.of("x", "y"));
        assertThat(sets.get(2)).isEmpty();      // procedure 3. kümeyi döndürmedi
        verify(clearPs).execute();
    }
}
