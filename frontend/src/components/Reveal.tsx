// =============================================================================
// components/Reveal.tsx — sayfa kaydırıldıkça içeriği yumuşakça gösteren sarmalayıcı
// -----------------------------------------------------------------------------
// NE YAPAR? İçindeki öğe ekrana girene kadar .reveal (saydam + 24px aşağıda) kalır; ekrana
// girince .reveal--visible eklenir ve CSS geçişiyle yerine kayarak belirir.
// NASIL? Tarayıcının IntersectionObserver API'si: "bu öğe görünür alana girdi mi?" sorusunu
// kaydırma olayını sürekli dinlemeden, tarayıcının kendisi verimli biçimde cevaplar.
// Bir kez göründükten sonra gözlem bırakılır (unobserve): yukarı kaydırınca tekrar saklanmaz.
// delay: kart ızgarasında kartların sırayla (kademeli) gelmesi için milisaniye gecikme.
// ERİŞİLEBİLİRLİK: "hareketi azalt" tercihi olan kullanıcıda styles/global.css geçiş süresini
// sıfırlar; ayrıca IntersectionObserver yoksa (çok eski tarayıcı) içerik hemen görünür.
// BAĞLANTI: pages/public/HomePage.tsx, HotelPage.tsx; stil styles/components.css ".reveal".
// =============================================================================
import { useEffect, useRef, useState, type CSSProperties, type ElementType, type ReactNode } from 'react'

interface RevealProps {
  children: ReactNode
  // Hangi HTML öğesiyle çizileceği (varsayılan div; listede "li", bölümde "section").
  as?: ElementType
  delay?: number
  className?: string
}

export function Reveal({ children, as: Tag = 'div', delay = 0, className }: RevealProps) {
  const ref = useRef<HTMLElement>(null)
  // Tarayıcı desteklemiyorsa baştan görünür başla (içerik asla gizli kalmasın).
  const [visible, setVisible] = useState(() => typeof IntersectionObserver === 'undefined')

  useEffect(() => {
    const element = ref.current
    if (!element || visible) return
    const observer = new IntersectionObserver((entries) => {
      if (entries.some((e) => e.isIntersecting)) {
        setVisible(true)
        observer.unobserve(element)
      }
    }, { threshold: 0.12, rootMargin: '0px 0px -40px 0px' }) // öğenin %12'si görününce, alttan 40px önce
    observer.observe(element)
    // Temizlik: sayfadan çıkılınca gözlemci kapatılır (bellek sızıntısı olmasın).
    return () => observer.disconnect()
  }, [visible])

  return (
    <Tag
      ref={ref}
      className={['reveal', visible && 'reveal--visible', className].filter(Boolean).join(' ')}
      // CSS değişkeni olarak gecikme: transition-delay: var(--reveal-delay).
      style={{ '--reveal-delay': `${delay}ms` } as CSSProperties}
    >
      {children}
    </Tag>
  )
}
