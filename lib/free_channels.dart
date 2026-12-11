import 'package:http/http.dart' as http;

class FreeChannel {
  final String name;
  final String category;
  final String url;
  final String logo;

  FreeChannel({
    required this.name,
    required this.category,
    required this.url,
    required this.logo,
  });
}

// 1. Liste intégrée prête à l'emploi (Algérie, MBC, France, Sports)
final List<FreeChannel> defaultFreeChannels = [];


// 2. Fonction pour mettre à jour depuis le lien GitHub IPTV-org en ligne
Future<List<FreeChannel>> fetchM3uFromGithub() async {
  try {
    final response = await http.get(Uri.parse('https://iptv-org.github.io/iptv/index.m3u'));
    if (response.statusCode != 200) return defaultFreeChannels;

    final lines = response.body.split('\n');
    final List<FreeChannel> parsed = [];
    String? currentName;
    String? currentLogo;
    String currentCategory = "Autres";

    for (var line in lines) {
      line = line.trim();
      if (line.startsWith('#EXTINF:')) {
        final nameMatch = RegExp(r',(.+)$').firstMatch(line);
        final logoMatch = RegExp(r'tvg-logo="([^"]*)"').firstMatch(line);
        currentName = nameMatch?.group(1)?.trim() ?? "Chaîne";
        currentLogo = logoMatch?.group(1) ?? "";

        if (line.contains('.dz@')) {
          currentCategory = "Algérie";
        } else if (currentName.toUpperCase().contains('MBC')) {
          currentCategory = "MBC";
        } else if (line.contains('.fr@')) {
          currentCategory = "France";
        } else if (line.contains('group-title="Sports"')) {
          currentCategory = "Sports";
        } else {
          currentName = null; // Ignore les autres pays pour garder l'app rapide
        }
      } else if (line.startsWith('http') && currentName != null) {
        parsed.add(FreeChannel(
          name: currentName,
          category: currentCategory,
          url: line,
          logo: currentLogo ?? "",
        ));
        currentName = null;
      }
    }
    return parsed.isNotEmpty ? parsed : defaultFreeChannels;
  } catch (_) {
    return defaultFreeChannels;
  }
}
