import 'package:flutter/material.dart';

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  static const _effectiveDate = '3 Aralık 2026';
  static const _sections = <(String, List<String>)>[
    (
      "Uygulama hakkında",
      [
        "Ezan Zamanı, seçtiğiniz yerin namaz vakitlerini ve Ramazan imsakiyesini "
            "gösterir, yerel hatırlatmaları zamanlar ve kıble yönünü hesaplar. "
            "Uygulamada hesap oluşturma özelliği bulunmaz.",
      ],
    ),
    (
      "Android’de konum ve yer seçimi",
      [
        "Yayıma hazırlanan Android sürümünde, Konumum düğmesine bastığınızda ve "
            "sistemden izin verdiğinizde uygulama cihazınızın yaklaşık konumunu bir kez "
            "almayı dener. Bulunan il veya ilçe önerisini onaylayabilir, değiştirebilir "
            "ya da iptal edebilirsiniz. Onay verene kadar kayıtlı yeriniz korunur. "
            "Konum izni vermeden de il ve ilçenizi elle seçebilirsiniz. Android’de "
            "kıble yönü kayıtlı il veya ilçenin koordinatlarına göre hesaplanır ve "
            "pusula yönü cihazın sensörlerinden okunur.",
        "Önceki Android sürümleri, izin verilirse Konumum veya Kıble için hassas "
            "cihaz konumuna erişebilir. Konumun nasıl kullanıldığı, cihazınızda yüklü "
            "uygulama sürümüne bağlıdır.",
      ],
    ),
    (
      "iOS’ta konum ve kıble",
      [
        "Konumum düğmesine bastığınızda veya Kıble ekranını açtığınızda uygulama "
            "cihaz konumunu bir kez isteyebilir. Sonucun doğruluğu iOS konum izninize "
            "ve hassas konum ayarınıza bağlıdır. Konumum ile bulunan il veya ilçe "
            "doğrudan uygulanabilir. Yer seçimini elle değiştirebilirsiniz. Kıble açısı "
            "ve pusula yönü cihazda hesaplanır. Uygulamanın konum iznini cihaz "
            "ayarlarından yönetebilirsiniz.",
      ],
    ),
    (
      "Konum çözümleme ve vakit hizmetleri",
      [
        "Cihazın enlem ve boylamı, il veya ilçeyi bulmak için Android’in ya da "
            "Apple’ın konum çözümleme hizmetine iletilir. Seçili yerin koordinatı "
            "uygulamada önceden tanımlı değilse yer adı da koordinata çevrilmek üzere "
            "bu hizmete verilebilir. Platform hizmeti bu işlemler için ağ kullanabilir.",
        "Ezan Zamanı namaz vakitlerini almak için seçili yere ait koordinatları, "
            "tarihi ve hesaplama yöntemini HTTPS üzerinden Aladhan’a gönderir. Ramazan "
            "imsakiyesi için seçili il veya ilçe bilgisi, ülke ve ilgili takvim ve "
            "hesaplama bilgileri gönderilir. Namaz vakti sorgusunda kullanılan "
            "koordinatlar seçili yeri temsil eder.",
      ],
    ),
    (
      "Cihazda saklanan bilgiler",
      [
        "Seçili il ve ilçe, favori yerler, tema ve bildirim tercihleri uygulama "
            "verilerinde saklanır. Android ana ekran widget’ı seçili yer adını, vakit "
            "çizelgesini ve sıradaki vakit bilgilerini cihazda saklar ve okur. Namaz "
            "vakti hatırlatmaları işletim sistemi üzerinden yerel olarak zamanlanır. "
            "Bildirimleri uygulama veya cihaz ayarlarından yönetebilirsiniz.",
      ],
    ),
    (
      "Reklamlar ve gizlilik seçenekleri",
      [
        "Ezan Zamanı reklam göstermek için Google AdMob kullanır. Google’ın reklam "
            "hizmetleri IP adresini, cihaz veya reklam tanımlayıcılarını, uygulama "
            "etkileşimlerini ve tanılama bilgilerini reklam sunma, ölçüm ve "
            "sahtekârlığı önleme gibi amaçlarla işleyebilir. Uygulamanın konum izni "
            "kapalı olsa bile Google, IP adresinden genel konum tahmini yapabilir.",
        "Uygulama, Google Kullanıcı Mesajlaşma Platformu (UMP) ile reklam gizliliği "
            "tercihinin gerekip gerekmediğini kontrol eder ve gerektiğinde ilgili formu "
            "gösterir. Ayarlar’da Gizlilik seçenekleri gösterildiğinde formu yeniden "
            "açabilirsiniz. iOS’ta reklam yapılandırmasına ve sistem durumuna bağlı "
            "olarak Apple’ın App Tracking Transparency (ATT) izin istemi "
            "gösterilebilir. İzleme iznini iOS ayarlarından yönetebilirsiniz.",
      ],
    ),
    (
      "Saklama ve silme",
      [
        "Yerel tercihler uygulama verilerinde tutulur. Yer ve bildirim "
            "tercihlerinizi uygulama içinde değiştirebilirsiniz. İşletim sisteminizin "
            "sunduğu uygulama verilerini temizleme veya uygulamayı kaldırma "
            "işlemleriyle cihazdaki uygulama verilerini yönetebilirsiniz. Yedekleme ve "
            "geri yükleme, işletim sistemi ve cihaz ayarlarına bağlıdır.",
        "Cihazda yapılan temizlik, üçüncü taraf hizmetlerinin kendi kayıtlarını "
            "otomatik olarak silmez. Harici sağlayıcılardaki kayıtların saklanması ve "
            "silinmesi ilgili hizmetin koşullarına ve sunduğu kontrollere bağlıdır.",
      ],
    ),
    (
      "İletişim",
      [
        "Gizlilik, saklama veya silme hakkında sorularınız için veles10@gmail.com "
            "adresine yazabilirsiniz.",
      ],
    ),
    (
      "Hizmet sağlayıcılarının açıklamaları",
      [
        "Google Gizlilik Politikası · Apple Gizlilik Politikası · Aladhan hizmet koşulları",
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Gizlilik Politikası')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Ezan Zamanı Gizlilik Politikası',
              style: textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Taslak yürürlük tarihi: $_effectiveDate',
              style: textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            for (final (heading, paragraphs) in _sections)
              _PolicyCard(heading: heading, paragraphs: paragraphs),
          ],
        ),
      ),
    );
  }
}

class _PolicyCard extends StatelessWidget {
  const _PolicyCard({required this.heading, required this.paragraphs});

  final String heading;
  final List<String> paragraphs;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(heading, style: textTheme.titleMedium),
            for (final paragraph in paragraphs) ...[
              const SizedBox(height: 8),
              Text(paragraph, style: textTheme.bodyLarge),
            ],
          ],
        ),
      ),
    );
  }
}
