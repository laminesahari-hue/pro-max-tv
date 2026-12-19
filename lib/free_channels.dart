import 'package:http/http.dart' as http;

class FreeChannel {
  final String name;
  final String category;
  final String url;
  final String logo;
  final String? userAgent;
  final String? referer;

  FreeChannel({
    required this.name,
    required this.category,
    required this.url,
    required this.logo,
    this.userAgent,
    this.referer,
  });
}

final List<FreeChannel> defaultFreeChannels = [];

Future<List<FreeChannel>> fetchM3uFromGithub() async {
  try {
    final response = await http
                        .get(Uri.parse('https://' 'iptv-org.github.io/iptv/index.m3u'))
      
      
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) return defaultFreeChannels;

    final lines = response.body.split('\n');
    final List<FreeChannel> parsed = [];
    String? currentName;
    String? currentLogo;
    String currentCategory = "";
    String? currentUa;
    String? currentRef;

    final frKeywords = [
      'FRANCE ', 'BFM', 'CNEWS', 'LCI', 'ARTE', 'TF1', 'M6', 'W9', 'TMC',
      'GULLI', 'TV5', 'EURONEWS', 'C8', 'CSTAR', 'NRJ', 'CHERIE', 'RMC'
    ];
    final sportKeywords = [
      'BEIN', 'EUROSPORT', 'HEDDAF', 'RMC SPORT', 'CANAL+ SPORT', 'SSC',
      'AD SPORTS', 'ALKASS', 'ARRYADIA', 'ON TIME'
    ];

    for (var line in lines) {
      line = line.trim();
      if (line.startsWith('#EXTINF:')) {
        final nameMatch = RegExp(r',([^,]+)$').firstMatch(line);
        
        final logoMatch = RegExp(r'tvg-logo="([^"]*)"').firstMatch(line);
        final rawName = nameMatch?.group(1)?.trim() ?? "";
        final upperName = rawName.toUpperCase();
        currentLogo = logoMatch?.group(1) ?? "";
        currentUa = null;
        currentRef = null;

        if (line.contains('.dz@') ||
            upperName.contains('ALGERIE') ||
            upperName.contains('ECHOROUK') ||
            upperName.contains('ENNAHAR') ||
            upperName.contains('EL BILAD') ||
            upperName.contains('SAMIRA')) {
          currentName = rawName;
          currentCategory = "Algérie";
        } else if (upperName.contains('MBC')) {
          currentName = rawName;
          currentCategory = "MBC";
        } else if (sportKeywords.any((k) => upperName.contains(k))) {
          currentName = rawName;
          currentCategory = "Sports";
        } else if (line.contains('.fr@') ||
            frKeywords.any((k) => upperName.contains(k))) {
          currentName = rawName;
          currentCategory = "France";
        } else {
          currentName = null;
        }
      } else if (line.startsWith('#EXTVLCOPT:http-user-agent=')) {
        currentUa = line.substring('#EXTVLCOPT:http-user-agent='.length).trim();
      } else if (line.startsWith('#EXTVLCOPT:http-referrer=')) {
        currentRef = line.substring('#EXTVLCOPT:http-referrer='.length).trim();
      } else if (line.startsWith('http') && currentName != null) {
        parsed.add(FreeChannel(
          name: currentName,
          category: currentCategory,
          url: line,
          logo: currentLogo ?? "",
          userAgent: currentUa,
          referer: currentRef,
        ));
        currentName = null;
        currentUa = null;
        currentRef = null;
      }
    }

    parsed.sort((a, b) => a.name.compareTo(b.name));
    return parsed;
  } catch (_) {
    return defaultFreeChannels;
  }
}
