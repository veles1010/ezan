import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'privacy_policy_screen.dart';

class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  // package_info_plus is already registered by the app's dependency graph.
  static const _packageInfo = MethodChannel(
    'dev.fluttercommunity.plus/package_info',
  );
  late final Future<String?> _version = _readVersion();

  Future<String?> _readVersion() async {
    try {
      final info = await _packageInfo.invokeMapMethod<String, Object?>(
        'getAll',
      );
      final version = info?['version'];
      final build = info?['buildNumber'];
      if (version is String &&
          version.trim().isNotEmpty &&
          build is String &&
          build.trim().isNotEmpty) {
        return '${version.trim()}+${build.trim()}';
      }
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Hakkında')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Ezan Zamanı',
                    style: textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  FutureBuilder<String?>(
                    future: _version,
                    builder: (context, snapshot) {
                      final version = snapshot.data;
                      if (version == null) return const SizedBox.shrink();
                      return Text(
                        'Sürüm: $version',
                        style: textTheme.bodyMedium,
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Ezan Zamanı, namaz vakitlerini takip etmeye, hatırlatmalar '
                    'almaya ve kıble yönünü bulmaya yardımcı olan sade bir '
                    'uygulamadır.',
                    style: textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Geliştirici: Veles',
                    style: textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const ExpansionTile(
            leading: Icon(Icons.place_outlined),
            title: Text('Koordinat kaynakları ve lisanslar'),
            childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              SelectableText(
                'Yerleşim merkezi koordinatları: GeoNames, 5 Aralık 2026 '
                'Türkiye veri dökümü. Merkez kayıtları seçildi ve il/ilçe '
                'adları eşleştirme için normalleştirildi. '
                'Yedi önceki yerel kayıt korundu. '
                'GeoNames verileri © GeoNames katkıcıları, CC BY 4.0.\n'
                'https://www.geonames.org/\n'
                'https://download.geonames.org/export/dump/readme.txt\n'
                'https://creativecommons.org/licenses/by/4.0/\n\n'
                'İdari kimlik ve sınır doğrulaması: Türkiye COD-AB v01, '
                'Harita Genel Müdürlüğü / OCHA HDX, 26 Ocak 2026 GeoJSON '
                'paketi. CC BY 3.0 IGO. Sınırlar yerleşim merkezlerini '
                'doğrulamak için kullanıldı.\n'
                'https://data.humdata.org/dataset/cod-ab-tur\n'
                'https://creativecommons.org/licenses/by/3.0/igo/',
              ),
            ],
          ),
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const Text('Gizlilik Politikası'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => const PrivacyPolicyScreen(),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
