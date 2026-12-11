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
final List<FreeChannel> defaultFreeChannels = [
  // ALGÉRIE
  FreeChannel(name: "AL24 News", category: "Algérie", url: "https://easybroadcast.io", logo: "https://imgur.com"),
  FreeChannel(name: "Echorouk News (1080p)", category: "Algérie", url: "http://omxx.net", logo: "https://imgur.com"),
  FreeChannel(name: "Echorouk TV (1080p)", category: "Algérie", url: "http://omxx.net", logo: "https://imgur.com"),
  FreeChannel(name: "El Bilad TV (1080p)", category: "Algérie", url: "http://omxx.net", logo: "https://imgur.com"),
  FreeChannel(name: "El-Heddaf TV (1080p)", category: "Algérie", url: "https://elheddaftv.com", logo: "https://imgur.com"),
  FreeChannel(name: "Elwatania TV (1080i)", category: "Algérie", url: "https://work.gd", logo: "https://imgur.com"),
  FreeChannel(name: "Ennahar TV (1080p)", category: "Algérie", url: "http://omxx.net", logo: "https://imgur.com"),

  // GROUPE MBC
  FreeChannel(name: "MBC 1 (1080p)", category: "MBC", url: "https://edgenextcdn.net", logo: "https://imgur.com"),
  FreeChannel(name: "MBC 4 (1080p)", category: "MBC", url: "https://edgenextcdn.net", logo: "https://imgur.com"),
  FreeChannel(name: "MBC 5 (1080p)", category: "MBC", url: "https://edgenextcdn.net", logo: "https://imgur.com"),
  FreeChannel(name: "MBC Drama (1080p)", category: "MBC", url: "https://edgenextcdn.net", logo: "https://imgur.com"),
  FreeChannel(name: "MBC Masr (1080p)", category: "MBC", url: "https://edgenextcdn.net", logo: "https://imgur.com"),
  FreeChannel(name: "MBC Masr 2 (1080p)", category: "MBC", url: "https://edgenextcdn.net", logo: "https://imgur.com"),

  // FRANCE
  FreeChannel(name: "France 2 (1080p)", category: "France", url: "https://cdn-redge.media", logo: "https://wikimedia.org"),
  FreeChannel(name: "France 3 (1080p)", category: "France", url: "https://cdn-redge.media", logo: "https://wikimedia.org"),
  FreeChannel(name: "France 5 (1080p)", category: "France", url: "https://cdn-redge.media", logo: "https://wikimedia.org"),
  FreeChannel(name: "BFM TV (1080p)", category: "France", url: "https://cdn-redge.media", logo: "https://imgur.com"),
  FreeChannel(name: "France 24 (1080p)", category: "France", url: "https://freem3u.xyz", logo: "https://imgur.com"),
  FreeChannel(name: "Arte France (1080p)", category: "France", url: "http://5.180.164", logo: "https://imgur.com"),

  // SPORTS
  FreeChannel(name: "beIN Sports 1 France (720p)", category: "Sports", url: "http://92.118.39", logo: "https://imgur.com"),
  FreeChannel(name: "beIN Sports English 1 (576p)", category: "Sports", url: "http://27.124.71", logo: "https://imgur.com"),
  FreeChannel(name: "beIN Sports English 2 (576p)", category: "Sports", url: "http://27.124.71", logo: "https://imgur.com"),
  FreeChannel(name: "Eurosport 1 France (1080p)", category: "Sports", url: "https://cdn-redge.media", logo: "https://imgur.com"),
  FreeChannel(name: "Eurosport 2 France (1080p)", category: "Sports", url: "https://cdn-redge.media", logo: "https://imgur.com"),
];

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
