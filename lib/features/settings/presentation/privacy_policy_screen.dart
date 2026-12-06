import 'package:flutter/material.dart';

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  static const _effectiveDate = '6 Aralık 2026';
  static const _intro =
      'Ezan Zamanı seçtiğiniz yer için namaz vakitlerini, Ramazan imsakiyesini ve kıble yönünü gösterir. İsterseniz vakit hatırlatmaları ayarlayabilirsiniz. Uygulamada hesap oluşturma veya harici hesapla giriş bulunmaz.';
  static const _sections = <(String, List<String>)>[
    (
      'Konum ve vakit sorguları',
      [
        'Android 1.0.1 sürümünde Konumum düğmesine dokunup sistem izni verdiğinizde uygulama yaklaşık cihaz konumunu bir defalık isteyebilir. Önerilen il veya ilçeyi onaylayabilir ya da elle seçim yapabilirsiniz. Bu sürüm Android’de kıble açısını seçili yer üzerinden hesaplar. Android 1.0.1’den önceki sürümlerde Konumum veya Kıble ekranı, verdiğiniz sistem iznine bağlı olarak hassas konum isteyebilir.',
        'iOS’ta Konumum veya Kıble ekranı cihaz konumu isteyebilir. Konumun doğruluğu verdiğiniz izne ve iOS’un Hassas Konum ayarına bağlıdır. Android ve iOS’ta konum izinlerini cihaz ayarlarından yönetebilirsiniz.',
        'Konumum özelliği, koordinatlardan il ve ilçe bulmak için cihaz platformunun coğrafi kodlama hizmetini kullanır. Yer koordinatı hazır bulunmadığında platform hizmetine il veya ilçe adı da iletilebilir. Bu hizmet, cihazın yapılandırmasına göre bir ağ sağlayıcısı kullanabilir.',
        'Namaz vakitlerini getirmek için Aladhan’a HTTPS üzerinden seçili yerin koordinatları, tarih ve hesaplama yöntemi gönderilir. İmsakiye sorguları il veya ilçe, ülke, takvim ve yöntem bilgisi kullanır. Vakit sorgusundaki koordinatlar seçili yeri temsil eder. Yer elle seçildiğinde de çevrimiçi vakit sorgusu bu yer bilgisiyle yapılır.',
        'Android 1.0.1 sürümünde bildirim takvimini güncel tutmak için uygulama açık değilken de Aladhan’dan vakit bilgisi istenebilir. Bu sorgular daha önce seçtiğiniz il veya ilçeyi temsil eden koordinatları, ilgili tarihleri ve hesaplama yöntemini kullanır. Android’in arka plan çalışma koşulları sorgunun zamanını etkiler.',
        'Güncellemeden sonra uygulama, seçili yerin koordinatlarını o yer için cihazda kayıtlı bilgilerden veya uygulamayla gelen il ve ilçe koordinat kataloğundan alabilir. Bu arka plan vakit sorguları için cihazınızın anlık konumu istenmez. Bazı yerlerde bu işlem için uygulamayı açmanız gerekebilir. Doğrulanmış vakitler mevcut olduğunda Android, hatırlatmaları bugün dahil yedi takvim gününe kadar cihazda planlayabilir.',
      ],
    ),
    (
      'Reklam ve gizlilik tercihleri',
      [
        'Uygulama reklam göstermek için Google AdMob kullanır. Android’de Google Mobile Ads SDK, varsayılan olarak IP adresi, reklam veya cihaz tanımlayıcıları, uygulama etkileşimleri, kilitlenme günlükleri ve performans tanılama bilgilerini toplar ve Google ile paylaşır. Google bu verileri reklam sunma, ölçüm ve sahtekârlığı önleme amacıyla işleyebilir. Verilerin işlenmesi SDK sürümüne, reklam yapılandırmasına ve gizlilik tercihlerinize göre değişebilir. Cihaz konum izni kapalıyken de IP adresinden genel konum tahmini yapılabilir.',
        'Uygulama sürümüne ve bölgeye bağlı olarak Google’ın UMP gizlilik formu gösterilebilir. Sunulduğu durumlarda reklam gizliliği tercihlerinizi Ayarlar → Gizlilik Seçenekleri üzerinden yönetebilirsiniz. iOS’ta Apple’ın Uygulama Takibi Şeffaflığı (ATT) izni de istenebilir. Takip veya reklam kişiselleştirme tercihleriniz, reklam sunumu ve güvenlik için gerekli bazı işlemleri durdurmayabilir.',
      ],
    ),
    (
      'Yerel saklama ve bildirimler',
      [
        'Seçili yer, favoriler, tema, vakit önbelleği ve bildirim tercihleri cihazda saklanabilir. Android ana ekran widget’ı seçili yer adını ve vakitleri cihazdaki verilerden okur. Hatırlatmalar cihazda planlanır. Bunları uygulama ayarlarından ve cihazın bildirim ayarlarından yönetebilirsiniz.',
        'Cihazınızın sunduğu uygulama verisi temizleme veya kaldırma seçenekleri yerel verileri yönetmenizi sağlar. Cihaz yedekleri işletim sistemi ayarlarınıza bağlıdır. Yerel temizleme, Aladhan, Google veya başka bir platform sağlayıcısı tarafından işlenmiş kayıtları otomatik olarak silmez. Harici kayıtlarla ilgili saklama ve silme bilgileri için ilgili sağlayıcının açıklamalarına başvurabilirsiniz.',
      ],
    ),
    (
      'İletişim',
      [
        'Gizlilikle ilgili sorularınız için veles10@gmail.com adresine yazabilirsiniz.',
      ],
    ),
  ];
  static const _references = <(String, String)>[
    ('Google gizlilik politikası', 'https://policies.google.com/privacy'),
    (
      'Google AdMob veri açıklaması',
      'https://developers.google.com/admob/android/privacy/play-data-disclosure',
    ),
    (
      'Android coğrafi kodlama',
      'https://developer.android.com/reference/android/location/Geocoder',
    ),
    (
      'Apple coğrafi kodlama',
      'https://developer.apple.com/documentation/corelocation/clgeocoder',
    ),
    ('Apple gizlilik politikası', 'https://www.apple.com/legal/privacy/'),
    ('Aladhan hizmet koşulları', 'https://aladhan.com/credits-and-terms'),
    ('Aladhan vakit hizmeti', 'https://aladhan.com/prayer-times-api'),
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
              'Yürürlük tarihi: $_effectiveDate',
              style: textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            Text(_intro, style: textTheme.bodyLarge),
            const SizedBox(height: 12),
            for (final (heading, paragraphs) in _sections)
              _PolicyCard(heading: heading, paragraphs: paragraphs),
            for (final (label, url) in _references)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                child: SelectableText('$label\n$url'),
              ),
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
