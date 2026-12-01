import 'package:flutter/material.dart';

class AppConstants {
  static const String defaultApiUrl = 'http://localhost:3000';

  static const Map<String, String> categoryLabels = {
    'all': 'All',
    'isp': 'Internet / ISP',
    'mobile': 'Mobile',
    'tv': 'TV / Cable',
    'streaming': 'Streaming',
    'gaming': 'Gaming',
    'banking': 'Banking',
    'cloud': 'Cloud & Dev',
    'social': 'Social',
    'power': 'Power',
  };

  static const Map<String, IconData> categoryIcons = {
    'all': Icons.grid_view_rounded,
    'isp': Icons.wifi_rounded,
    'mobile': Icons.phone_iphone_rounded,
    'tv': Icons.tv_rounded,
    'streaming': Icons.movie_outlined,
    'gaming': Icons.sports_esports_rounded,
    'banking': Icons.account_balance_rounded,
    'cloud': Icons.cloud_queue_rounded,
    'social': Icons.chat_bubble_outline_rounded,
    'power': Icons.bolt_rounded,
  };

  static const Map<String, String> problemLabels = {
    'no_connection': 'No connection / Total blackout',
    'slow': 'Slow speeds',
    'intermittent': 'Keeps dropping',
    'tv': 'TV / video issues',
    'phone': 'Phone / calls',
    'login': 'Login / account',
    'app': 'App or website error',
    'payments': 'Payments failed',
    'power': 'Power outage',
  };

  /// Problem types the server accepts for each category (mirrors
  /// src/lib/services.ts). The server rejects any other combination.
  static const Map<String, List<String>> problemTypesByCategory = {
    'isp': ['no_connection', 'slow', 'intermittent', 'tv', 'phone'],
    'tv': ['tv', 'no_connection', 'app'],
    'mobile': ['no_connection', 'slow', 'phone', 'intermittent'],
    'streaming': ['app', 'tv', 'login'],
    'gaming': ['no_connection', 'login', 'app'],
    'banking': ['login', 'app', 'payments'],
    'cloud': ['app', 'login', 'slow'],
    'social': ['app', 'login', 'slow'],
    'power': ['power'],
  };

  static List<String> problemTypesFor(String? category) =>
      problemTypesByCategory[category] ?? const ['no_connection', 'slow', 'app'];

  /// Every service the server tracks: ID → (name, category). Mirrors
  /// src/lib/services.ts (a test checks they match). Used where the app needs
  /// the full list without a connection, e.g. reporting while offline.
  static const Map<String, (String, String)> serviceCatalog = {
    'spectrum': ('Spectrum', 'isp'),
    'xfinity': ('Xfinity (Comcast)', 'isp'),
    'att-internet': ('AT&T Internet', 'isp'),
    'verizon-fios': ('Verizon Fios', 'isp'),
    'cox': ('Cox', 'isp'),
    'optimum': ('Optimum', 'isp'),
    'frontier': ('Frontier', 'isp'),
    'centurylink': ('CenturyLink / Quantum Fiber', 'isp'),
    'google-fiber': ('Google Fiber', 'isp'),
    'starlink': ('Starlink', 'isp'),
    'tmobile-home': ('T-Mobile Home Internet', 'isp'),
    'mediacom': ('Mediacom', 'isp'),
    'windstream': ('Windstream / Kinetic', 'isp'),
    'wow': ('WOW!', 'isp'),
    'verizon-wireless': ('Verizon Wireless', 'mobile'),
    'att-wireless': ('AT&T Wireless', 'mobile'),
    'tmobile': ('T-Mobile', 'mobile'),
    'boost': ('Boost Mobile', 'mobile'),
    'directv': ('DIRECTV', 'tv'),
    'dish': ('DISH', 'tv'),
    'youtube-tv': ('YouTube TV', 'tv'),
    'netflix': ('Netflix', 'streaming'),
    'youtube': ('YouTube', 'streaming'),
    'disney-plus': ('Disney+', 'streaming'),
    'hulu': ('Hulu', 'streaming'),
    'max': ('Max', 'streaming'),
    'spotify': ('Spotify', 'streaming'),
    'prime-video': ('Prime Video', 'streaming'),
    'psn': ('PlayStation Network', 'gaming'),
    'xbox-live': ('Xbox Live', 'gaming'),
    'steam': ('Steam', 'gaming'),
    'fortnite': ('Fortnite', 'gaming'),
    'roblox': ('Roblox', 'gaming'),
    'nintendo': ('Nintendo Switch Online', 'gaming'),
    'chase': ('Chase', 'banking'),
    'bank-of-america': ('Bank of America', 'banking'),
    'wells-fargo': ('Wells Fargo', 'banking'),
    'capital-one': ('Capital One', 'banking'),
    'paypal': ('PayPal', 'banking'),
    'cash-app': ('Cash App', 'banking'),
    'aws': ('Amazon Web Services', 'cloud'),
    'cloudflare': ('Cloudflare', 'cloud'),
    'github': ('GitHub', 'cloud'),
    'microsoft-365': ('Microsoft 365', 'cloud'),
    'zoom': ('Zoom', 'cloud'),
    'instagram': ('Instagram', 'social'),
    'facebook': ('Facebook', 'social'),
    'x': ('X (Twitter)', 'social'),
    'discord': ('Discord', 'social'),
    'tiktok': ('TikTok', 'social'),
    'power-grid': ('Power (all utilities)', 'power'),
  };

  /// Home internet providers, with the server's service IDs.
  static const Map<String, String> internetProviders = {
    'spectrum': 'Spectrum',
    'xfinity': 'Xfinity (Comcast)',
    'att-internet': 'AT&T Internet',
    'verizon-fios': 'Verizon Fios',
    'cox': 'Cox',
    'optimum': 'Optimum',
    'frontier': 'Frontier',
    'centurylink': 'CenturyLink / Quantum Fiber',
    'google-fiber': 'Google Fiber',
    'starlink': 'Starlink',
    'tmobile-home': 'T-Mobile Home Internet',
    'mediacom': 'Mediacom',
    'windstream': 'Windstream / Kinetic',
    'wow': 'WOW!',
  };

  /// Providers people pay a monthly bill for, for the credit claimer.
  static const Map<String, String> billedProviders = {
    ...internetProviders,
    'verizon-wireless': 'Verizon Wireless',
    'att-wireless': 'AT&T Wireless',
    'tmobile': 'T-Mobile',
    'boost': 'Boost Mobile',
    'directv': 'DIRECTV',
    'dish': 'DISH',
  };

  /// Older app versions saved these IDs, which the server doesn't know.
  static const Map<String, String> legacyProviderIds = {
    'verizon': 'verizon-fios',
    't-mobile': 'tmobile-home',
  };

  static const List<String> usStates = [
    'AL', 'AK', 'AZ', 'AR', 'CA', 'CO', 'CT', 'DE', 'FL', 'GA',
    'HI', 'ID', 'IL', 'IN', 'IA', 'KS', 'KY', 'LA', 'ME', 'MD',
    'MA', 'MI', 'MN', 'MS', 'MO', 'MT', 'NE', 'NV', 'NH', 'NJ',
    'NM', 'NY', 'NC', 'ND', 'OH', 'OK', 'OR', 'PA', 'RI', 'SC',
    'SD', 'TN', 'TX', 'UT', 'VT', 'VA', 'WA', 'WV', 'WI', 'WY', 'DC'
  ];
}
