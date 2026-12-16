import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';

// Home Appliance Fix BD — auth talks to the live backend; other
// sections still use cached/demo data until wired section by section.
const apiBase = String.fromEnvironment('HAFBD_API_BASE_URL',
    defaultValue: 'https://home-appliance-fix-bd.vercel.app/api');

class Palette {
  final String name;
  final Color bg, surface, card, accent, accent2, pink, muted;
  const Palette(this.name, this.bg, this.surface, this.card, this.accent,
      this.accent2, this.pink, this.muted);
}

const palettes = <Palette>[
  Palette(
      'Navy Purple',
      Color(0xFF070B1E),
      Color(0xFF111733),
      Color(0xFF161E42),
      Color(0xFF8B5CF6),
      Color(0xFF22D3EE),
      Color(0xFFEC4899),
      Color(0xFF9AA3C7)),
  Palette(
      'Emerald Night',
      Color(0xFF04150F),
      Color(0xFF0A241B),
      Color(0xFF0E2E22),
      Color(0xFF10B981),
      Color(0xFFA3E635),
      Color(0xFFF59E0B),
      Color(0xFF8FB8A6)),
  Palette(
      'Sunset Rose',
      Color(0xFF1A0714),
      Color(0xFF2B0E22),
      Color(0xFF38132C),
      Color(0xFFF43F5E),
      Color(0xFFFB923C),
      Color(0xFFFACC15),
      Color(0xFFC79AB2)),
  Palette(
      'Ocean Blue',
      Color(0xFF03101F),
      Color(0xFF08203A),
      Color(0xFF0B2A4A),
      Color(0xFF0EA5E9),
      Color(0xFF38BDF8),
      Color(0xFF818CF8),
      Color(0xFF8FB3CC)),
  Palette(
      'Royal Gold',
      Color(0xFF140F02),
      Color(0xFF241B06),
      Color(0xFF2E230A),
      Color(0xFFF59E0B),
      Color(0xFFFACC15),
      Color(0xFFFB7185),
      Color(0xFFC2B28A)),
];
Palette get _pal => palettes[app.themeIdx];
Color get kBg => _pal.bg;
Color get kSurface => _pal.surface;
Color get kCard => _pal.card;
Color get kPurple => _pal.accent;
Color get kCyan => _pal.accent2;
Color get kPink => _pal.pink;
Color get kMuted => _pal.muted;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Start restoring the cached session/settings immediately, in parallel
  // with the first frame + short entrance. Nothing blocks on disk I/O:
  // SplashGate only waits for this future (with a timeout fallback).
  app.loadCache();
  runApp(const TechSebaApp());
}

class TechSebaApp extends StatelessWidget {
  const TechSebaApp({super.key});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (_, __) => MaterialApp(
        title: app.appName,
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: kBg,
          colorScheme: ColorScheme.dark(
              primary: kPurple, secondary: kCyan, surface: kSurface),
          cardTheme: CardTheme(
            color: kCard,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            elevation: 0,
          ),
          inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: kSurface,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Color(0xFF2A3468))),
            enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: Color(0xFF2A3468))),
            focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: kPurple, width: 1.6)),
            labelStyle: TextStyle(color: kMuted),
            hintStyle: TextStyle(color: kMuted),
          ),
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              backgroundColor: kPurple,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14)),
              textStyle:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
          appBarTheme: AppBarTheme(
              backgroundColor: kBg, elevation: 0, centerTitle: false),
          useMaterial3: true,
        ),
        home: const SplashGate(),
      ),
    );
  }
}

// ---------------- State ----------------
class Post {
  String author, role, time, caption;
  IconData icon;
  List<Color> grad;
  String? imagePath;
  int likes, shares;
  String? myReaction;
  List<String> comments;
  bool mine;
  Post(this.author, this.role, this.time, this.caption, this.icon, this.grad,
      {this.likes = 0,
      this.shares = 0,
      List<String> comments = const [],
      this.mine = false,
      this.imagePath})
      : comments = List.of(comments);
}

class Chat {
  String name, role, last, time;
  int unread;
  bool online, group;
  List<(bool, String)> msgs;
  Chat(this.name, this.role, this.last, this.time,
      {this.unread = 0,
      this.online = false,
      this.group = false,
      List<(bool, String)> msgs = const []})
      : msgs = List.of(msgs);
}

class Product {
  String name, details, seller;
  int price;
  IconData icon;
  bool part;
  Product(this.name, this.price, this.details, this.seller, this.icon,
      {this.part = false});
}

class AppState extends ChangeNotifier {
  bool bn = true;
  bool loggedIn = false;
  String? authToken;
  String name = '', email = '', role = 'user'; // user | technician
  bool femaleVoice = true;
  String bio = 'এসি ও ফ্রিজ সার্ভিসে অভিজ্ঞ। বাসায় গিয়ে সার্ভিস দিই।';
  String work = 'AC & Fridge Technician', location = 'ঢাকা, মিরপুর';
  String age = '২৮', experience = '৬ বছর';
  String? avatarPath, coverPath;
  final referCode = 'TECHSEBA-2026';
  final ads = <String, bool>{
    'dashboard': true,
    'feed': true,
    'shop': true,
    'profile': true,
  };
  int bookings = 2, orders = 3;
  int themeIdx = 0;
  int appIconIdx = 0;
  String? appIconImage;
  final bannedUsers = <String>{};
  String appName = 'Home Appliance Fix BD';
  String logoAsset = 'assets/app_icon.png';
  int iconVariant = 1;
  bool soundRingtone = true, soundMessage = true, soundNotification = true;
  // Force update (local config demo)
  String latestVersion = '1.0.1';
  int latestCode = 2;
  String updateUrl = 'https://example.com/home-appliance-fix-bd.apk';
  bool forceUpdate = false;
  // Live broadcast (demo)
  bool liveOn = false;
  String liveTitle = 'লাইভ সার্ভিস ক্লাস';
  // Wallet / commission (demo)
  int commissionPct = 10;
  int walletBalance = 4250;
  final ledger = <(String, int, String)>[
    ('এসি সার্ভিস — সুমাইয়া আক্তার', 900, 'আজ'),
    ('কমিশন কাটা (১০%)', -90, 'আজ'),
    ('ফ্রিজ মেরামত — তানভীর আহমেদ', 700, 'গতকাল'),
    ('কমিশন কাটা (১০%)', -70, 'গতকাল'),
    ('পেআউট (bKash)', -2000, '৩ দিন আগে'),
  ];
  bool ownerPromoOn = true;
  String ownerPromoTitle = 'Cumilla Elite Cooling Refrigeration';
  String ownerPromoDesc =
      'এসি, ফ্রিজ, ওয়াশিং মেশিন সার্ভিস ও স্পেয়ার পার্টস — কুমিল্লায় বিশ্বস্ত সেবা!';
  String? ownerPromoImage;
  final payouts = <(String, int, String, String)>[
    ('রফিকুল ইসলাম', 2000, 'bKash', 'সম্পন্ন'),
    ('কামাল হোসেন', 1500, 'Nagad', 'সম্পন্ন'),
    ('আরিফুল হক', 1800, 'bKash', 'অপেক্ষমাণ'),
  ];
  final deletedUsers = <String>{};
  // Admin broadcast banner/notice (demo, local)
  String bannerTitle = '', bannerDesc = '';
  String? bannerImage;
  final bannerSections = <String>{'dashboard', 'feed'};
  bool bannerOn = false;
  final notices = <(String, String, String)>[]; // type,title,desc
  // Server-driven texts concept (demo: edited in Admin, applied live)
  final texts = <String, String>{
    'tagline': 'টেকনিশিয়ান সার্ভিস, কমিউনিটি ও শপ — এক অ্যাপে',
    'welcome': 'আসসালামু আলাইকুম',
    'offer': 'এসি সার্ভিসে ২০% ছাড়!',
  };
  final hiddenPosts = <Post>{};
  String devCredit = 'Cumilla Elite Cooling Refrigeration 🚀✅💥';
  String whatsappLink = 'https://wa.me/8801XXXXXXXXX';
  String telegramLink = 'https://t.me/yourusername';
  bool get isAdmin => role == 'admin' || email.toLowerCase() == 'apurboislamsiyam640@gmail.com';
  String t(String b, String e) => bn ? b : e;
  void update(void Function() fn) {
    fn();
    notifyListeners();
    persistSoon();
  }

  // ---- Cached session / profile / settings / data (SharedPreferences) ----
  // One JSON blob, written debounced after any update() so typing/taps
  // never block on disk. Login therefore survives app restarts and the
  // user is never asked to log in again unless they log out.
  bool cacheReady = false;
  Future<void>? _loadFuture;
  Timer? _saveTimer;
  static const _cacheKey = 'hafbd_cache_v1';

  Future<void> loadCache() => _loadFuture ??= _loadCache();
  Future<void> _loadCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw != null && raw.isNotEmpty) {
        _applyCache(jsonDecode(raw) as Map<String, dynamic>);
      }
    } catch (_) {
      // Corrupt/unavailable cache: fall back to in-memory defaults.
    }
    cacheReady = true;
    notifyListeners();
  }

  void persistSoon() {
    if (!cacheReady) return; // never overwrite cache before it is read
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 250), saveCache);
  }

  Future<void> saveCache() async {
    if (!cacheReady) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cacheKey, jsonEncode(_toCache()));
    } catch (_) {}
  }

  static const _iconByName = <String, IconData>{
    'ac_unit': Icons.ac_unit,
    'kitchen': Icons.kitchen,
    'local_laundry_service': Icons.local_laundry_service,
    'handyman': Icons.handyman,
    'settings': Icons.settings,
    'thermostat': Icons.thermostat,
    'water_drop': Icons.water_drop,
    'battery_charging_full': Icons.battery_charging_full,
    'microwave': Icons.microwave,
    'sell': Icons.sell,
    'engineering': Icons.engineering,
    'inventory_2': Icons.inventory_2,
  };
  static String _iconName(IconData i) => _iconByName.entries
      .firstWhere((e) => e.value == i,
          orElse: () => const MapEntry('handyman', Icons.handyman))
      .key;
  static IconData _icon(String? n) => _iconByName[n] ?? Icons.handyman;

  Map<String, dynamic> _postJson(Post p) => {
        'author': p.author,
        'role': p.role,
        'time': p.time,
        'caption': p.caption,
        'icon': _iconName(p.icon),
        'grad': [for (final c in p.grad) c.value],
        'imagePath': p.imagePath,
        'likes': p.likes,
        'shares': p.shares,
        'myReaction': p.myReaction,
        'comments': p.comments,
        'mine': p.mine,
      };
  Map<String, dynamic> _productJson(Product p) => {
        'name': p.name,
        'price': p.price,
        'details': p.details,
        'seller': p.seller,
        'icon': _iconName(p.icon),
        'part': p.part,
      };

  Map<String, dynamic> _toCache() => {
        'bn': bn,
        'loggedIn': loggedIn,
        'authToken': authToken,
        'name': name,
        'email': email,
        'role': role,
        'femaleVoice': femaleVoice,
        'bio': bio,
        'work': work,
        'location': location,
        'age': age,
        'experience': experience,
        'avatarPath': avatarPath,
        'coverPath': coverPath,
        'ads': ads,
        'bookings': bookings,
        'orders': orders,
        'themeIdx': themeIdx,
        'appIconIdx': appIconIdx,
        'appIconImage': appIconImage,
        'bannedUsers': bannedUsers.toList(),
        'appName': appName,
        'logoAsset': logoAsset,
        'iconVariant': iconVariant,
        'soundRingtone': soundRingtone,
        'soundMessage': soundMessage,
        'soundNotification': soundNotification,
        'latestVersion': latestVersion,
        'latestCode': latestCode,
        'updateUrl': updateUrl,
        'forceUpdate': forceUpdate,
        'liveTitle': liveTitle,
        'commissionPct': commissionPct,
        'walletBalance': walletBalance,
        'ledger': [
          for (final l in ledger) [l.$1, l.$2, l.$3]
        ],
        'ownerPromoOn': ownerPromoOn,
        'ownerPromoTitle': ownerPromoTitle,
        'ownerPromoDesc': ownerPromoDesc,
        'ownerPromoImage': ownerPromoImage,
        'payouts': [
          for (final x in payouts) [x.$1, x.$2, x.$3, x.$4]
        ],
        'deletedUsers': deletedUsers.toList(),
        'bannerTitle': bannerTitle,
        'bannerDesc': bannerDesc,
        'bannerImage': bannerImage,
        'bannerSections': bannerSections.toList(),
        'bannerOn': bannerOn,
        'notices': [
          for (final n in notices) [n.$1, n.$2, n.$3]
        ],
        'texts': texts,
        'devCredit': devCredit,
        'whatsappLink': whatsappLink,
        'telegramLink': telegramLink,
        'friends': friends,
        'showNewUserBanner': showNewUserBanner,
        'posts': [for (final p in posts) _postJson(p)],
        'hiddenCaptions': [
          for (final p in hiddenPosts) '${p.author}|${p.caption}'
        ],
        'chats': [
          for (final c in chats)
            {
              'name': c.name,
              'role': c.role,
              'last': c.last,
              'time': c.time,
              'unread': c.unread,
              'online': c.online,
              'group': c.group,
              'msgs': [
                for (final m in c.msgs) [m.$1, m.$2]
              ],
            }
        ],
        'requests': [
          for (final r in requests) [r.$1, r.$2]
        ],
        'products': [for (final p in products) _productJson(p)],
        'parts': [for (final p in parts) _productJson(p)],
        'cart': [for (final p in cart) _productJson(p)],
      };

  void _applyCache(Map<String, dynamic> j) {
    T? v<T>(String k) => j[k] is T ? j[k] as T : null;
    bn = v<bool>('bn') ?? bn;
    loggedIn = v<bool>('loggedIn') ?? loggedIn;
    authToken = v<String>('authToken') ?? authToken;
    name = v<String>('name') ?? name;
    email = v<String>('email') ?? email;
    role = v<String>('role') ?? role;
    femaleVoice = v<bool>('femaleVoice') ?? femaleVoice;
    bio = v<String>('bio') ?? bio;
    work = v<String>('work') ?? work;
    location = v<String>('location') ?? location;
    age = v<String>('age') ?? age;
    experience = v<String>('experience') ?? experience;
    avatarPath = v<String>('avatarPath');
    coverPath = v<String>('coverPath');
    if (j['ads'] is Map) {
      (j['ads'] as Map).forEach((k, val) {
        if (val is bool) ads['$k'] = val;
      });
    }
    bookings = v<int>('bookings') ?? bookings;
    orders = v<int>('orders') ?? orders;
    themeIdx = (v<int>('themeIdx') ?? 0).clamp(0, palettes.length - 1);
    appIconIdx = v<int>('appIconIdx') ?? appIconIdx;
    appIconImage = v<String>('appIconImage');
    if (j['bannedUsers'] is List) {
      bannedUsers
        ..clear()
        ..addAll((j['bannedUsers'] as List).map((e) => '$e'));
    }
    appName = v<String>('appName') ?? appName;
    logoAsset = v<String>('logoAsset') ?? logoAsset;
    iconVariant = v<int>('iconVariant') ?? iconVariant;
    soundRingtone = v<bool>('soundRingtone') ?? soundRingtone;
    soundMessage = v<bool>('soundMessage') ?? soundMessage;
    soundNotification = v<bool>('soundNotification') ?? soundNotification;
    latestVersion = v<String>('latestVersion') ?? latestVersion;
    latestCode = v<int>('latestCode') ?? latestCode;
    updateUrl = v<String>('updateUrl') ?? updateUrl;
    forceUpdate = v<bool>('forceUpdate') ?? forceUpdate;
    liveTitle = v<String>('liveTitle') ?? liveTitle;
    commissionPct = v<int>('commissionPct') ?? commissionPct;
    walletBalance = v<int>('walletBalance') ?? walletBalance;
    if (j['ledger'] is List) {
      ledger
        ..clear()
        ..addAll((j['ledger'] as List)
            .whereType<List>()
            .map((l) => ('${l[0]}', (l[1] as num).toInt(), '${l[2]}')));
    }
    ownerPromoOn = v<bool>('ownerPromoOn') ?? ownerPromoOn;
    ownerPromoTitle = v<String>('ownerPromoTitle') ?? ownerPromoTitle;
    ownerPromoDesc = v<String>('ownerPromoDesc') ?? ownerPromoDesc;
    ownerPromoImage = v<String>('ownerPromoImage');
    if (j['payouts'] is List) {
      payouts
        ..clear()
        ..addAll((j['payouts'] as List).whereType<List>().map(
            (x) => ('${x[0]}', (x[1] as num).toInt(), '${x[2]}', '${x[3]}')));
    }
    if (j['deletedUsers'] is List) {
      deletedUsers
        ..clear()
        ..addAll((j['deletedUsers'] as List).map((e) => '$e'));
    }
    bannerTitle = v<String>('bannerTitle') ?? bannerTitle;
    bannerDesc = v<String>('bannerDesc') ?? bannerDesc;
    bannerImage = v<String>('bannerImage');
    if (j['bannerSections'] is List) {
      bannerSections
        ..clear()
        ..addAll((j['bannerSections'] as List).map((e) => '$e'));
    }
    bannerOn = v<bool>('bannerOn') ?? bannerOn;
    if (j['notices'] is List) {
      notices
        ..clear()
        ..addAll((j['notices'] as List)
            .whereType<List>()
            .map((n) => ('${n[0]}', '${n[1]}', '${n[2]}')));
    }
    if (j['texts'] is Map) {
      (j['texts'] as Map).forEach((k, val) => texts['$k'] = '$val');
    }
    devCredit = v<String>('devCredit') ?? devCredit;
    whatsappLink = v<String>('whatsappLink') ?? whatsappLink;
    telegramLink = v<String>('telegramLink') ?? telegramLink;
    friends = v<int>('friends') ?? friends;
    showNewUserBanner = v<bool>('showNewUserBanner') ?? showNewUserBanner;
    Product productFrom(Map m) => Product(
        '${m['name']}',
        (m['price'] as num?)?.toInt() ?? 0,
        '${m['details']}',
        '${m['seller']}',
        _icon(m['icon'] as String?),
        part: m['part'] == true);
    if (j['posts'] is List) {
      posts
        ..clear()
        ..addAll((j['posts'] as List).whereType<Map>().map((m) {
          final p = Post(
              '${m['author']}',
              '${m['role']}',
              '${m['time']}',
              '${m['caption']}',
              _icon(m['icon'] as String?),
              [
                for (final c in (m['grad'] as List? ?? const []))
                  Color((c as num).toInt())
              ],
              likes: (m['likes'] as num?)?.toInt() ?? 0,
              shares: (m['shares'] as num?)?.toInt() ?? 0,
              comments: [
                for (final c in (m['comments'] as List? ?? const [])) '$c'
              ],
              mine: m['mine'] == true,
              imagePath: m['imagePath'] as String?);
          p.myReaction = m['myReaction'] as String?;
          if (p.grad.isEmpty) p.grad = [kPurple, kCyan];
          return p;
        }));
      final hidden = {
        for (final h in (j['hiddenCaptions'] as List? ?? const [])) '$h'
      };
      hiddenPosts
        ..clear()
        ..addAll(
            posts.where((p) => hidden.contains('${p.author}|${p.caption}')));
    }
    if (j['chats'] is List) {
      chats
        ..clear()
        ..addAll((j['chats'] as List).whereType<Map>().map((m) => Chat(
                '${m['name']}', '${m['role']}', '${m['last']}', '${m['time']}',
                unread: (m['unread'] as num?)?.toInt() ?? 0,
                online: m['online'] == true,
                group: m['group'] == true,
                msgs: [
                  for (final x in (m['msgs'] as List? ?? const []))
                    if (x is List) (x[0] == true, '${x[1]}')
                ])));
    }
    if (j['requests'] is List) {
      requests
        ..clear()
        ..addAll((j['requests'] as List)
            .whereType<List>()
            .map((r) => ('${r[0]}', '${r[1]}')));
    }
    for (final key in ['products', 'parts', 'cart']) {
      if (j[key] is List) {
        final target = key == 'products'
            ? products
            : key == 'parts'
                ? parts
                : cart;
        target
          ..clear()
          ..addAll((j[key] as List).whereType<Map>().map(productFrom));
      }
    }
  }

  final posts = <Post>[
    Post(
        'রফিকুল ইসলাম',
        'টেকনিশিয়ান',
        '২ ঘণ্টা আগে',
        'আজ মিরপুরে একটি ১.৫ টন ইনভার্টার এসির গ্যাস রিচার্জ ও মাস্টার সার্ভিস সম্পন্ন করলাম। কুলিং এখন একদম পারফেক্ট!',
        Icons.ac_unit,
        [const Color(0xFF22D3EE), const Color(0xFF8B5CF6)],
        likes: 128,
        shares: 12,
        comments: ['কাজটা খুব ভালো হয়েছে ভাই!', 'চার্জ কত নিলেন?']),
    Post(
        'সুমাইয়া আক্তার',
        'ইউজার',
        '৫ ঘণ্টা আগে',
        'টেকসেবা থেকে ফ্রিজ মেরামত করালাম। টেকনিশিয়ান ভাই সময়মতো এসেছেন, ব্যবহারও খুব ভালো। ধন্যবাদ টেকসেবা!',
        Icons.kitchen,
        [const Color(0xFFEC4899), const Color(0xFF8B5CF6)],
        likes: 86,
        shares: 4,
        comments: ['আমিও সার্ভিস নিয়েছি, ভালো।']),
    Post(
        'কামাল হোসেন',
        'টেকনিশিয়ান',
        'গতকাল',
        'ওয়াশিং মেশিনের ড্রেন পাম্প বদলে দিলাম। যেকোনো ব্র্যান্ডের ওয়াশিং মেশিন মেরামতে যোগাযোগ করুন।',
        Icons.local_laundry_service,
        [const Color(0xFF8B5CF6), const Color(0xFFEC4899)],
        likes: 54,
        shares: 7),
  ];

  final chats = <Chat>[
    Chat('রফিকুল ইসলাম', 'টেকনিশিয়ান', 'আগামীকাল সকাল ১০টায় আসব ইনশাআল্লাহ',
        '১০:৩২',
        unread: 2,
        online: true,
        msgs: [
          (false, 'আসসালামু আলাইকুম, এসিটা ঠান্ডা হচ্ছে না।'),
          (true, 'ওয়ালাইকুম আসসালাম। ফিল্টার পরিষ্কার করেছেন?'),
          (false, 'করেছি, তবুও ঠান্ডা কম।'),
          (true, 'আগামীকাল সকাল ১০টায় আসব ইনশাআল্লাহ'),
        ]),
    Chat('সুমাইয়া আক্তার', 'ইউজার', 'ধন্যবাদ ভাইয়া', 'গতকাল',
        online: true,
        msgs: [
          (false, 'ফ্রিজটা এখন ঠিকমতো ঠান্ডা হচ্ছে।'),
          (false, 'ধন্যবাদ ভাইয়া'),
        ]),
    Chat('ঢাকা টেকনিশিয়ান গ্রুপ', 'গ্রুপ • ২৪৮ সদস্য',
        'কামাল: নতুন স্পেয়ার পার্টস এসেছে', '৯:১৫',
        unread: 5,
        group: true,
        msgs: [
          (false, 'কামাল: নতুন স্পেয়ার পার্টস এসেছে'),
          (false, 'রফিক: দাম কেমন?'),
        ]),
    Chat('IPS সার্ভিস টিম', 'গ্রুপ • ৮৬ সদস্য', 'ব্যাটারি চেকআপ অফার চলছে',
        'সোমবার',
        group: true, msgs: [(false, 'ব্যাটারি চেকআপ অফার চলছে')]),
  ];

  final requests = <(String, String)>[
    ('তানভীর আহমেদ', 'টেকনিশিয়ান • উত্তরা'),
    ('নুসরাত জাহান', 'ইউজার • ধানমন্ডি'),
  ];
  int friends = 342;
  bool showNewUserBanner = true;

  final products = <Product>[
    Product('ব্যবহৃত ১.৫ টন এসি (Samsung)', 32000,
        '২ বছর ব্যবহৃত, গ্যাস ফুল, রিমোটসহ', 'রফিকুল', Icons.ac_unit),
    Product('ডাবল ডোর ফ্রিজ (Walton)', 28000, '৩৪৮ লিটার, একদম ভালো কন্ডিশন',
        'সুমাইয়া', Icons.kitchen),
    Product('ওয়াশিং মেশিন ৭ কেজি', 18500, 'ফ্রন্ট লোড, মোটর নতুন', 'কামাল',
        Icons.local_laundry_service),
  ];
  final parts = <Product>[
    Product('এসি কম্প্রেসর ১.৫ টন', 8500, 'অরিজিনাল, ৬ মাস ওয়ারেন্টি',
        'টেকসেবা শপ', Icons.settings,
        part: true),
    Product('ফ্রিজ থার্মোস্ট্যাট', 650, 'সব ব্র্যান্ডে চলবে', 'টেকসেবা শপ',
        Icons.thermostat,
        part: true),
    Product('ওয়াশিং মেশিন ড্রেন পাম্প', 1200, 'LG/Samsung কম্প্যাটিবল',
        'টেকসেবা শপ', Icons.water_drop,
        part: true),
    Product('IPS ব্যাটারি ২০০Ah', 21500, 'টিউবুলার, ৩০ মাস ওয়ারেন্টি',
        'টেকসেবা শপ', Icons.battery_charging_full,
        part: true),
    Product('মাইক্রোওয়েভ ম্যাগনেট্রন', 2400, '১০০০W, অরিজিনাল', 'টেকসেবা শপ',
        Icons.microwave,
        part: true),
  ];
  final cart = <Product>[];
}

final app = AppState();

// ---------------- AI knowledge base (offline, demo) ----------------
class Kb {
  final String cat, brand, code, title, cause, fix;
  const Kb(this.cat, this.brand, this.code, this.title, this.cause, this.fix);
}

const kbCats = [
  'সব',
  'AC',
  'Fridge',
  'Washing',
  'Microwave',
  'IPS/Inverter',
  'Non-Inverter'
];
const kbData = <Kb>[
  Kb(
      'AC',
      'Samsung / LG / Walton / Singer / Vision / General',
      'E1 / CH01',
      'রুম সেন্সর ত্রুটি',
      'ইনডোর তাপমাত্রা সেন্সর খোলা/শর্ট বা কানেক্টর ঢিলা।',
      'পাওয়ার বন্ধ করে সেন্সর কানেক্টর খুলে আবার লাগান। মাল্টিমিটারে সেন্সর রেজিস্ট্যান্স (সাধারণত ১০kΩ) মাপুন; অস্বাভাবিক হলে সেন্সর বদলান।'),
  Kb(
      'AC',
      'Daikin / Gree / Midea / Haier',
      'E4 / F1',
      'আউটডোর সেন্সর / কমিউনিকেশন ত্রুটি',
      'ইনডোর-আউটডোর তার বা আউটডোর PCB সমস্যা।',
      'ইনডোর-আউটডোর সংযোগ তার ও টার্মিনাল পরীক্ষা করুন। ভোল্টেজ স্থিতিশীল কিনা দেখুন; PCB ত্রুটি হলে টেকনিশিয়ান ডাকুন।'),
  Kb(
      'AC',
      'সব ব্র্যান্ড',
      'ঠান্ডা হচ্ছে না',
      'কুলিং কম',
      'ফিল্টার ময়লা, গ্যাস কম, বা আউটডোর ফ্যান ধীর।',
      'ফিল্টার ধুয়ে শুকিয়ে লাগান। আউটডোর ইউনিটের চারপাশ ফাঁকা রাখুন। তবু ঠান্ডা না হলে গ্যাস প্রেশার চেক করান — নিজে গ্যাস ভরবেন না।'),
  Kb(
      'Fridge',
      'Walton / Singer / Samsung / LG / Vision',
      'ঠান্ডা হচ্ছে না',
      'ফ্রিজ ঠান্ডা হচ্ছে না',
      'দরজার গ্যাসকেট লিক, কনডেনসার ময়লা বা গ্যাস কম।',
      'দরজা ঠিকমতো বন্ধ হচ্ছে কিনা দেখুন, গ্যাসকেট পরিষ্কার করুন। পেছনের কয়েলের ধুলো পরিষ্কার করুন। কম্প্রেসর চললেও ঠান্ডা না হলে গ্যাস/কম্প্রেসর চেক করান।'),
  Kb(
      'Fridge',
      'Samsung / LG',
      'E / 88 ডিসপ্লে',
      'সেন্সর ত্রুটি কোড',
      'ডিফ্রস্ট বা রুম সেন্সর ত্রুটি।',
      'ফ্রিজ ১০ মিনিট বন্ধ রেখে আবার চালু করুন। কোড থেকে গেলে সেন্সর বদলাতে টেকনিশিয়ান ডাকুন।'),
  Kb(
      'Washing',
      'LG / Samsung / Walton / Singer',
      'OE / 5C',
      'পানি বের হচ্ছে না (ড্রেন এরর)',
      'ড্রেন পাইপ বন্ধ/বাঁকা বা ড্রেন পাম্প নষ্ট।',
      'ড্রেন পাইপ সোজা করে নিচুতে রাখুন, ফিল্টার পরিষ্কার করুন। পাম্প থেকে শব্দ না এলে পাম্প বদলান।'),
  Kb(
      'Washing',
      'LG / Samsung / Haier',
      'IE / 4C',
      'পানি ঢুকছে না',
      'কল বন্ধ, ইনলেট ফিল্টার বন্ধ বা পানির প্রেশার কম।',
      'কল খুলুন, ইনলেট পাইপের জালি ফিল্টার পরিষ্কার করুন। প্রেশার কম হলে বুস্টার পাম্প লাগতে পারে।'),
  Kb(
      'Washing',
      'সব ব্র্যান্ড',
      'UE / কাঁপুনি',
      'অতিরিক্ত কাঁপুনি / আনব্যালান্স',
      'কাপড় একদিকে জমে গেছে বা মেশিন সমান বসেনি।',
      'কাপড় ছড়িয়ে দিন, মেশিনের পা সমান করুন। ট্রান্সপোর্ট বোল্ট খোলা হয়েছে কিনা নিশ্চিত হোন।'),
  Kb(
      'Microwave',
      'Samsung / LG / Walton / Singer',
      'গরম হচ্ছে না',
      'খাবার গরম হচ্ছে না',
      'ম্যাগনেট্রন, হাই-ভোল্টেজ ডায়োড বা ক্যাপাসিটর ত্রুটি।',
      'ভেতরে উচ্চ ভোল্টেজ থাকে — নিজে খুলবেন না। শুধু প্লাগ ও দরজার সুইচ চেক করুন, বাকিটা টেকনিশিয়ানকে দিন।'),
  Kb(
      'Microwave',
      'সব ব্র্যান্ড',
      'প্লেট ঘোরে না',
      'টার্নটেবল ঘুরছে না',
      'মোটর বা কাপলার ভাঙা, প্লেট ঠিকমতো বসেনি।',
      'প্লেট ও রোলার রিং ঠিকমতো বসান। তবু না ঘুরলে টার্নটেবল মোটর বদলাতে হবে।'),
  Kb(
      'IPS/Inverter',
      'Rahimafrooz / Luminous / Microtek / Walton',
      'ওভারলোড',
      'IPS ওভারলোড / বন্ধ হয়ে যায়',
      'লোড ক্ষমতার বেশি, বা ব্যাটারি দুর্বল।',
      'ফ্যান-লাইট ছাড়া ভারী লোড (ফ্রিজ/এসি) IPS-এ দেবেন না। ব্যাটারির পানি ও টার্মিনাল পরীক্ষা করুন।'),
  Kb(
      'IPS/Inverter',
      'সব ব্র্যান্ড',
      'ব্যাকআপ কম',
      'ব্যাকআপ সময় কমে গেছে',
      'ব্যাটারি পুরনো, পানি কম বা চার্জিং সমস্যা।',
      'ডিস্টিল্ড ওয়াটার লেভেল ঠিক রাখুন, টার্মিনাল পরিষ্কার করুন। ৩-৪ বছরের বেশি পুরনো ব্যাটারি বদলানো লাগতে পারে।'),
  Kb(
      'Non-Inverter',
      'Walton / Singer / Vision / General',
      'কম্প্রেসর স্টার্ট হয় না',
      'নন-ইনভার্টার এসি কম্প্রেসর চালু হয় না',
      'ক্যাপাসিটর দুর্বল, ভোল্টেজ কম বা ওভারলোড প্রোটেক্টর ট্রিপ।',
      'ভোল্টেজ স্ট্যাবিলাইজার ব্যবহার করুন। ক্যাপাসিটর ফুলে গেছে কিনা টেকনিশিয়ান দিয়ে চেক করান — নিজে হাত দেবেন না, চার্জ থাকতে পারে।'),
  Kb(
      'Non-Inverter',
      'সব ব্র্যান্ড',
      'বরফ জমে',
      'পাইপে বরফ জমে যায়',
      'গ্যাস কম বা এয়ারফ্লো বন্ধ।',
      'ফিল্টার পরিষ্কার করুন, ফ্যান স্পিড বাড়ান। বারবার বরফ জমলে গ্যাস লিক চেক করান।'),
];

// ---------------- Shared widgets ----------------
/// Skeleton shimmer placeholder — used instead of any spinner/progress
/// indicator while cached data or an image is still loading.
class Shimmer extends StatefulWidget {
  final double? width, height;
  final double radius;
  const Shimmer({super.key, this.width, this.height = 16, this.radius = 10});
  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1100))
    ..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, __) {
          final t = _c.value;
          return Container(
            width: widget.width,
            height: widget.height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.radius),
              gradient: LinearGradient(
                begin: Alignment(-1.5 + 3 * t, 0),
                end: Alignment(-0.5 + 3 * t, 0),
                colors: [kCard, kSurface, kCard],
              ),
            ),
          );
        },
      );
}

/// A few skeleton cards, shown while the cached session/data restores.
class SkeletonList extends StatelessWidget {
  final int count;
  const SkeletonList({super.key, this.count = 4});
  @override
  Widget build(BuildContext context) => ListView.builder(
        padding: const EdgeInsets.all(16),
        physics: const NeverScrollableScrollPhysics(),
        itemCount: count,
        itemBuilder: (_, __) => Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Row(children: [
                Shimmer(width: 44, height: 44, radius: 22),
                SizedBox(width: 12),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Shimmer(width: 140, height: 14),
                      SizedBox(height: 8),
                      Shimmer(width: 90, height: 11),
                    ])),
              ]),
              const SizedBox(height: 14),
              const Shimmer(height: 13),
              const SizedBox(height: 8),
              Shimmer(
                  width: MediaQuery.of(context).size.width * .55, height: 13),
              const SizedBox(height: 14),
              const Shimmer(height: 120, radius: 14),
            ]),
          ),
        ),
      );
}

/// Image with a shimmer placeholder + downscaled decode (cacheWidth),
/// so big photos never decode at full size on the UI thread.
Widget shimmerFrame(BuildContext context, Widget child, int? frame,
        bool wasSynchronouslyLoaded) =>
    frame == null ? const Shimmer(height: double.infinity, radius: 0) : child;

class FadeSlide extends StatelessWidget {
  final Widget child;
  final int delayMs;
  const FadeSlide({super.key, required this.child, this.delayMs = 0});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 380 + (delayMs > 240 ? 240 : delayMs)),
        curve: Curves.easeOutCubic,
        builder: (_, v, c) => Opacity(
            opacity: v,
            child:
                Transform.translate(offset: Offset(0, 18 * (1 - v)), child: c)),
        child: child,
      );
}

class AdSlot extends StatefulWidget {
  final String slot;
  const AdSlot({super.key, required this.slot});
  @override
  State<AdSlot> createState() => _AdSlotState();
}

class _AdSlotState extends State<AdSlot> {
  bool open = true, closed = false;
  @override
  Widget build(BuildContext context) {
    if (closed || app.ads[widget.slot] != true) {
      return const SizedBox.shrink();
    }
    return Card(
      color: const Color(0xFF1B1440),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.campaign, color: kPink, size: 18),
            const SizedBox(width: 6),
            Expanded(
                child: Text(
                    app.t(
                        'বিজ্ঞাপন • Sponsored (ডেমো)', 'Ad • Sponsored (Demo)'),
                    style: TextStyle(
                        color: kPink,
                        fontSize: 12,
                        fontWeight: FontWeight.w700))),
            IconButton(
                icon: Icon(open ? Icons.expand_less : Icons.expand_more,
                    color: kMuted),
                onPressed: () => setState(() => open = !open)),
            IconButton(
                icon: Icon(Icons.close, color: kMuted, size: 18),
                onPressed: () => setState(() => closed = true)),
          ]),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 300),
            crossFadeState:
                open ? CrossFadeState.showFirst : CrossFadeState.showSecond,
            firstChild: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                  app.t(
                      'এসি সার্ভিসে ২০% ছাড়! টেকসেবা অফার — এখনই বুক করুন। (ডেমো বিজ্ঞাপন, আসল অ্যাড নেটওয়ার্ক যুক্ত নয়)',
                      '20% off AC service! Book now. (Demo ad slot, no real ad network connected)'),
                  style: const TextStyle(color: Colors.white70)),
            ),
            secondChild: const SizedBox.shrink(),
          ),
        ]),
      ),
    );
  }
}

Widget avatar(String name, {double r = 22, String? path}) => CircleAvatar(
      radius: r,
      backgroundColor: kPurple,
      backgroundImage:
          path != null ? ResizeImage(FileImage(File(path)), width: 160) : null,
      child: path == null
          ? Text(name.isEmpty ? '?' : name.characters.first,
              style: TextStyle(fontSize: r * 0.8, fontWeight: FontWeight.bold))
          : null,
    );

void snack(BuildContext c, String m) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

Future<String?> pickPhoto(BuildContext c) async {
  try {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery);
    return x?.path;
  } catch (_) {
    if (c.mounted) snack(c, app.t('ছবি নেওয়া যায়নি', 'Could not pick photo'));
    return null;
  }
}

// ---------------- Auth ----------------
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  bool register = true;
  String role = 'user';
  final nameC = TextEditingController();
  final emailC = TextEditingController();
  final passC = TextEditingController();

  bool busy = false;
  Future<void> submit() async {
    if (busy) return;
    final email = emailC.text.trim().toLowerCase();
    if (email.isEmpty ||
        passC.text.length < 6 ||
        (register && nameC.text.trim().isEmpty)) {
      snack(context, app.t('সব ঘর পূরণ করুন, পাসওয়ার্ড কমপক্ষে ৬ অক্ষর',
          'Fill all fields, password at least 6 characters'));
      return;
    }
    setState(() => busy = true);
    try {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 12);
      final req = await client
          .postUrl(Uri.parse('$apiBase/auth/${register ? 'register' : 'login'}'))
          .timeout(const Duration(seconds: 15));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(register
          ? {'name': nameC.text.trim(), 'email': email, 'password': passC.text, 'role': role}
          : {'identifier': email, 'password': passC.text}));
      final resp = await req.close().timeout(const Duration(seconds: 20));
      final body = await resp.transform(utf8.decoder).join();
      client.close(force: true);
      final data = jsonDecode(body) as Map<String, dynamic>;
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final u = (data['user'] as Map?) ?? const {};
        app.update(() {
          app.authToken = data['token'] as String?;
          app.name = '${u['name'] ?? nameC.text.trim()}';
          app.email = '${u['email'] ?? email}';
          app.role = '${u['role'] ?? role}';
          app.loggedIn = true;
        });
        return;
      }
      if (mounted) {
        snack(context, app.t('হয়নি: ${data['error'] ?? resp.statusCode}',
            'Failed: ${data['error'] ?? resp.statusCode}'));
      }
    } catch (_) {
      // Server unreachable (not live yet / no internet): local session so
      // the user is never locked out. No password is stored.
      app.update(() {
        app.authToken = null;
        app.name = register ? nameC.text.trim() : email.split('@').first;
        app.email = email;
        app.role = email == 'apurboislamsiyam640@gmail.com' ? 'admin' : role;
        app.loggedIn = true;
      });
      if (mounted) {
        snack(context, app.t('সার্ভারে যোগাযোগ হয়নি, ফোনে লগইন হয়েছে',
            'Server unreachable, logged in on phone'));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(24), children: [
          const SizedBox(height: 24),
          Center(
            child: Container(
              width: 92,
              height: 92,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(colors: [kPurple, kCyan]),
                boxShadow: [
                  BoxShadow(
                      color: kPurple.withOpacity(.5),
                      blurRadius: 28,
                      spreadRadius: 2)
                ],
              ),
              child: ClipOval(
                  child: Image.asset(app.logoAsset,
                      width: 92, height: 92, fit: BoxFit.cover)),
            ),
          ),
          const SizedBox(height: 16),
          Center(
              child: Text(app.appName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 34, fontWeight: FontWeight.w900))),
          Center(
              child: Text(
                  app.t('টেকনিশিয়ান সার্ভিস, কমিউনিটি ও শপ — এক অ্যাপে',
                      'Technician service, community & shop in one app'),
                  style: TextStyle(color: kMuted))),
          const SizedBox(height: 8),
          Center(
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('বাংলা')),
                ButtonSegment(value: false, label: Text('English')),
              ],
              selected: {app.bn},
              onSelectionChanged: (s) => app.update(() => app.bn = s.first),
            ),
          ),
          const SizedBox(height: 24),
          Text(app.t('আপনি কে?', 'Who are you?'),
              style:
                  const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: _roleCard(
                    'technician',
                    Icons.engineering,
                    app.t('টেকনিশিয়ান', 'Technician'),
                    app.t('সার্ভিস দেবো, কাজ পাবো', 'I give service'))),
            const SizedBox(width: 12),
            Expanded(
                child: _roleCard(
                    'user',
                    Icons.person,
                    app.t('সাধারণ ইউজার', 'User'),
                    app.t('সার্ভিস নেবো', 'I need service'))),
          ]),
          const SizedBox(height: 20),
          if (register) ...[
            TextField(
                controller: nameC,
                decoration: InputDecoration(
                    labelText: app.t('আপনার নাম', 'Your name'),
                    prefixIcon: const Icon(Icons.badge))),
            const SizedBox(height: 12),
          ],
          TextField(
              controller: emailC,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(
                  labelText: app.t('ইমেইল', 'Email'),
                  prefixIcon: const Icon(Icons.email))),
          const SizedBox(height: 12),
          TextField(
              controller: passC,
              obscureText: true,
              decoration: InputDecoration(
                  labelText: app.t('পাসওয়ার্ড', 'Password'),
                  prefixIcon: const Icon(Icons.lock))),
          const SizedBox(height: 20),
          FilledButton(
              onPressed: busy ? null : submit,
              child: Text(register
                  ? app.t('রেজিস্ট্রেশন করুন', 'Register')
                  : app.t('লগইন করুন', 'Login'))),
          TextButton(
            onPressed: () => setState(() => register = !register),
            child: Text(register
                ? app.t('আগে থেকে অ্যাকাউন্ট আছে? লগইন করুন',
                    'Already have an account? Login')
                : app.t('নতুন? রেজিস্ট্রেশন করুন', 'New here? Register')),
          ),
          const SizedBox(height: 8),
          Text(
              app.t(
                  'ইমেইল ও পাসওয়ার্ড দিয়ে অ্যাকাউন্ট তৈরি করুন। Admin ইমেইল দিয়ে রেজিস্ট্রেশন করলে Admin Panel পাবেন।',
                  'Create account with email and password. Registering with the admin email gives Admin Panel.'),
              textAlign: TextAlign.center,
              style: TextStyle(color: kMuted, fontSize: 12)),
        ]),
      ),
    );
  }

  Widget _roleCard(String v, IconData icon, String title, String sub) {
    final sel = role == v;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => setState(() => role = v),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: sel
              ? const LinearGradient(
                  colors: [Color(0xFF3B2A7A), Color(0xFF173A5E)])
              : null,
          color: sel ? null : kSurface,
          border: Border.all(
              color: sel ? kPurple : const Color(0xFF2A3468),
              width: sel ? 2 : 1),
        ),
        child: Column(children: [
          Icon(icon, size: 36, color: sel ? kCyan : kMuted),
          const SizedBox(height: 8),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          Text(sub, style: TextStyle(color: kMuted, fontSize: 12)),
          if (sel) Icon(Icons.check_circle, color: kCyan, size: 18),
        ]),
      ),
    );
  }
}

// ---------------- Shell ----------------
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;
  final _visited = <int>{0}; // tabs build lazily, only when first opened
  void _go(int i) => setState(() {
        tab = i;
        _visited.add(i);
      });
  @override
  Widget build(BuildContext context) {
    Widget page(int i) => switch (i) {
          0 => Dashboard(goTab: _go),
          1 => const FeedPage(),
          2 => const MessengerPage(),
          3 => const ShopPage(),
          _ => const ProfilePage(),
        };
    final titles = [
      app.t('ড্যাশবোর্ড', 'Dashboard'),
      app.t('ফিড', 'Feed'),
      app.t('মেসেঞ্জার', 'Messenger'),
      app.t('শপ / সার্ভিস', 'Shop / Service'),
      app.t('আমার প্রোফাইল', 'My Profile'),
    ];
    final unread = app.chats.fold(0, (s, c) => s + c.unread);
    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
                gradient: LinearGradient(colors: [kPurple, kCyan]),
                borderRadius: BorderRadius.circular(10)),
            child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.asset(app.logoAsset,
                    width: 26, height: 26, fit: BoxFit.cover)),
          ),
          const SizedBox(width: 10),
          Text('${app.appName} • ${titles[tab]}',
              style:
                  const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
        ]),
        actions: [
          IconButton(
              icon: const Icon(Icons.language),
              tooltip: 'BN/EN',
              onPressed: () => app.update(() => app.bn = !app.bn)),
          IconButton(
              icon: const Icon(Icons.settings),
              onPressed: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const SettingsPage()))),
        ],
      ),
      // Visited tabs stay alive (instant switch, scroll kept); unvisited
      // tabs are not built at all, so startup only pays for Dashboard.
      body: IndexedStack(
        index: tab,
        children: [
          for (var i = 0; i < 5; i++)
            _visited.contains(i)
                ? KeyedSubtree(key: ValueKey(i), child: page(i))
                : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        backgroundColor: kSurface,
        indicatorColor: kPurple.withOpacity(.35),
        selectedIndex: tab,
        onDestinationSelected: _go,
        destinations: [
          NavigationDestination(
              icon: const Icon(Icons.dashboard_outlined),
              selectedIcon: Icon(Icons.dashboard, color: kCyan),
              label: titles[0]),
          NavigationDestination(
              icon: const Icon(Icons.dynamic_feed_outlined),
              selectedIcon: Icon(Icons.dynamic_feed, color: kCyan),
              label: titles[1]),
          NavigationDestination(
              icon: Badge(
                  isLabelVisible: unread > 0,
                  label: Text('$unread'),
                  child: const Icon(Icons.chat_bubble_outline)),
              selectedIcon: Icon(Icons.chat_bubble, color: kCyan),
              label: titles[2]),
          NavigationDestination(
              icon: const Icon(Icons.storefront_outlined),
              selectedIcon: Icon(Icons.storefront, color: kCyan),
              label: titles[3]),
          NavigationDestination(
              icon: const Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person, color: kCyan),
              label: titles[4]),
        ],
      ),
    );
  }
}

// ---------------- Dashboard ----------------
class Dashboard extends StatelessWidget {
  final void Function(int) goTab;
  const Dashboard({super.key, required this.goTab});
  @override
  Widget build(BuildContext context) {
    final unread = app.chats.fold(0, (s, c) => s + c.unread);
    final services = <(IconData, String, String)>[
      (Icons.ac_unit, 'এসি সার্ভিস', '৳৫০০ থেকে'),
      (Icons.kitchen, 'ফ্রিজ মেরামত', '৳৪০০ থেকে'),
      (Icons.local_laundry_service, 'ওয়াশিং মেশিন', '৳৪৫০ থেকে'),
      (Icons.microwave, 'মাইক্রোওয়েভ', '৳৩৫০ থেকে'),
      (Icons.battery_charging_full, 'IPS / ইনভার্টার', '৳৫০০ থেকে'),
      (Icons.electrical_services, 'ইলেকট্রিক কাজ', '৳৩০০ থেকে'),
    ];
    return ListView(padding: const EdgeInsets.all(16), children: [
      const BannerSlot(section: 'dashboard'),
      const LiveBanner(),
      const OwnerPromo(),
      FadeSlide(
          child: Row(children: [
        avatar(app.name, r: 26, path: app.avatarPath),
        const SizedBox(width: 12),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              app.bn
                  ? '${app.texts['welcome']}, ${app.name}'
                  : 'Hello, ${app.name}',
              style:
                  const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
          Text(
              app.role == 'technician'
                  ? app.t('টেকনিশিয়ান অ্যাকাউন্ট', 'Technician account')
                  : app.t('সাধারণ ইউজার অ্যাকাউন্ট', 'User account'),
              style: TextStyle(color: kMuted)),
        ])),
        Chip(
          avatar: const _LiveDot(),
          label: Text(app.t('লাইভ', 'Live')),
          backgroundColor: const Color(0xFF123524),
        ),
      ])),
      const SizedBox(height: 16),
      FadeSlide(delayMs: 80, child: _AiCard()),
      const SizedBox(height: 14),
      FadeSlide(
          delayMs: 140,
          child: Row(children: [
            _stat(Icons.chat_bubble, '$unread', app.t('নতুন মেসেজ', 'Messages'),
                () => goTab(2)),
            const SizedBox(width: 10),
            _stat(Icons.people, '${app.friends}', app.t('বন্ধু', 'Friends'),
                () => goTab(2)),
            const SizedBox(width: 10),
            _stat(Icons.event_available, '${app.bookings}',
                app.t('বুকিং', 'Bookings'), () => goTab(3)),
          ])),
      const SizedBox(height: 14),
      FadeSlide(
          delayMs: 200,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626)),
            icon: const Icon(Icons.emergency),
            label: Text(app.t('জরুরি সার্ভিস বুকিং', 'Emergency Booking')),
            onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const BookingPage(emergency: true))),
          )),
      const SizedBox(height: 18),
      Text(app.t('আমাদের সার্ভিসসমূহ', 'Our Services'),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      const SizedBox(height: 10),
      GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: .92),
        itemCount: services.length,
        itemBuilder: (_, i) => FadeSlide(
          delayMs: i * 50,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const BookingPage())),
            child: Card(
                child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                  Icon(services[i].$1, size: 34, color: kCyan),
                  const SizedBox(height: 8),
                  Text(services[i].$2,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 13)),
                  Text(services[i].$3,
                      style: TextStyle(color: kMuted, fontSize: 11)),
                ])),
          ),
        ),
      ),
      const SizedBox(height: 14),
      const AdSlot(slot: 'dashboard'),
      const SizedBox(height: 10),
      Card(
          child: ListTile(
        leading: Icon(Icons.info_outline, color: kCyan),
        title: Text(app.t('ডেমো ডেটা', 'Demo data')),
        subtitle: Text(app.t(
            'এই সংস্করণে সব তথ্য ফোনেই থাকে, সার্ভার এখনো যুক্ত হয়নি।',
            'In this version all data stays on the phone; no server connected yet.')),
      )),
    ]);
  }

  Widget _stat(IconData icon, String v, String label, VoidCallback onTap) =>
      Expanded(
          child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Card(
            child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Column(children: [
            Icon(icon, color: kPurple),
            const SizedBox(height: 6),
            Text(v,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
            Text(label, style: TextStyle(color: kMuted, fontSize: 12)),
          ]),
        )),
      ));
}

class _LiveDot extends StatefulWidget {
  const _LiveDot();
  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot>
    with SingleTickerProviderStateMixin {
  late final c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
      opacity: Tween(begin: .35, end: 1.0).animate(c),
      child: const Icon(Icons.circle, color: Color(0xFF22C55E), size: 12));
}

class _AiCard extends StatefulWidget {
  @override
  State<_AiCard> createState() => _AiCardState();
}

class _AiCardState extends State<_AiCard> with SingleTickerProviderStateMixin {
  late final c =
      AnimationController(vsync: this, duration: const Duration(seconds: 4))
        ..repeat(reverse: true);
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: c,
        builder: (_, __) => InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () => Navigator.push(
              context, MaterialPageRoute(builder: (_) => const AiPage())),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: LinearGradient(
                begin: Alignment(-1 + c.value, -1),
                end: Alignment(1, 1 - c.value),
                colors: const [
                  Color(0xFF4C1D95),
                  Color(0xFF7C3AED),
                  Color(0xFF0E7490)
                ],
              ),
              boxShadow: [
                BoxShadow(
                    color: kPurple.withOpacity(.45),
                    blurRadius: 24,
                    offset: const Offset(0, 8))
              ],
            ),
            child: Row(children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                    color: Colors.white.withOpacity(.18),
                    shape: BoxShape.circle),
                child:
                    const Icon(Icons.smart_toy, size: 38, color: Colors.white),
              ),
              const SizedBox(width: 16),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(
                        app.t('AI এজেন্ট — সমস্যা নির্ণয়',
                            'AI Agent — Diagnose'),
                        style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                            color: Colors.white)),
                    const SizedBox(height: 4),
                    Text(
                        app.t(
                            'এরর কোড, ব্র্যান্ড বা ছবি দিয়ে এসি/ফ্রিজ/ওয়াশিং/মাইক্রোওয়েভ/IPS-এর সমাধান জানুন (অফলাইন জ্ঞানভাণ্ডার)',
                            'Error code, brand or photo — AC/fridge/washing/microwave/IPS help (offline knowledge base)'),
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 13)),
                    const SizedBox(height: 8),
                    Chip(
                      label: Text(app.t('এখনই জিজ্ঞেস করুন →', 'Ask now →')),
                      backgroundColor: Colors.white,
                      labelStyle: const TextStyle(
                          color: Color(0xFF4C1D95),
                          fontWeight: FontWeight.w800),
                    ),
                  ])),
            ]),
          ),
        ),
      );
}

// ---------------- AI Agent ----------------
class AiPage extends StatefulWidget {
  const AiPage({super.key});
  @override
  State<AiPage> createState() => _AiPageState();
}

class _AiPageState extends State<AiPage> {
  String cat = 'সব', query = '';
  String? photo;
  final tts = FlutterTts();
  bool speaking = false;

  Future<void> speak(Kb k) async {
    try {
      await tts.setLanguage(app.bn ? 'bn-BD' : 'en-US');
      await tts.setPitch(app.femaleVoice ? 1.25 : 0.75);
      await tts.setSpeechRate(0.48);
      setState(() => speaking = true);
      await tts.speak('${k.title}. ${app.t('কারণ', 'Cause')}: ${k.cause}. '
          '${app.t('সমাধান', 'Fix')}: ${k.fix}');
      setState(() => speaking = false);
    } catch (_) {
      if (mounted) {
        snack(
            context,
            app.t('এই ফোনে ভয়েস চালানো যায়নি',
                'Voice not available on this phone'));
      }
    }
  }

  @override
  void dispose() {
    tts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = query.toLowerCase();
    final list = kbData
        .where((k) =>
            (cat == 'সব' || k.cat == cat) &&
            (q.isEmpty ||
                k.brand.toLowerCase().contains(q) ||
                k.code.toLowerCase().contains(q) ||
                k.title.contains(query) ||
                k.cat.toLowerCase().contains(q)))
        .toList();
    return Scaffold(
      appBar: AppBar(title: Text(app.t('AI এজেন্ট', 'AI Agent'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          color: const Color(0xFF1B1440),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: kPurple.withOpacity(.3),
                child: Icon(Icons.smart_toy, color: kCyan, size: 30),
              ),
              const SizedBox(width: 14),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(
                        app.t(
                            'আসসালামু আলাইকুম, ${app.name}! আমি আপনার AI এজেন্ট।',
                            'Hello, ${app.name}! I am your AI agent.'),
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 6),
                    Text(
                        app.t(
                            'আপনি ${app.role == 'technician' ? 'টেকনিশিয়ান' : 'ইউজার'} হিসেবে ${app.appName}-এ স্বাগতম। এসি, ফ্রিজ, ওয়াশিং মেশিন, মাইক্রোওয়েভ বা IPS-এর যেকোনো সমস্যায় এরর কোড, ব্র্যান্ড বা ছবি দিয়ে আমাকে জিজ্ঞেস করুন।\n\nমালিক: ${app.ownerPromoTitle} 🚀✅💥\n${app.ownerPromoDesc}\nযোগাযোগ: WhatsApp ও Telegram বাটন প্রোফাইল/সেটিংসে পাবেন।',
                            'Welcome to ${app.appName} as a ${app.role}. Ask me about AC, fridge, washing machine, microwave or IPS problems by error code, brand or photo.\n\nOwner: ${app.ownerPromoTitle} 🚀✅💥\n${app.ownerPromoDesc}'),
                        style: TextStyle(color: kMuted, height: 1.45)),
                  ])),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          color: const Color(0xFF3A2A10),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              const Icon(Icons.warning_amber, color: Color(0xFFFBBF24)),
              const SizedBox(width: 10),
              Expanded(
                  child: Text(
                      app.t(
                          'নিরাপত্তা: কাজের আগে মেইন পাওয়ার বন্ধ করুন। গ্যাস, ক্যাপাসিটর ও মাইক্রোওয়েভের ভেতরের কাজ নিজে করবেন না — টেকনিশিয়ান ডাকুন।',
                          'Safety: switch off main power first. Never do gas, capacitor or microwave-internal work yourself — call a technician.'),
                      style: const TextStyle(
                          color: Color(0xFFFDE68A), fontSize: 13))),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          onChanged: (v) => setState(() => query = v),
          decoration: InputDecoration(
            hintText: app.t(
                'এরর কোড বা ব্র্যান্ড লিখুন (যেমন E1, Samsung, Walton)',
                'Type error code or brand (e.g. E1, Samsung, Walton)'),
            prefixIcon: const Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final c in kbCats)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(c),
                  selected: cat == c,
                  selectedColor: kPurple,
                  onSelected: (_) => setState(() => cat = c),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
              child: OutlinedButton.icon(
            icon: const Icon(Icons.photo_camera),
            label: Text(app.t('সমস্যার ছবি দিন', 'Add problem photo')),
            onPressed: () async {
              final p = await pickPhoto(context);
              if (p != null) setState(() => photo = p);
            },
          )),
          const SizedBox(width: 10),
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(
                  value: true,
                  icon: const Icon(Icons.woman),
                  label: Text(app.t('মেয়ে', 'Female'))),
              ButtonSegment(
                  value: false,
                  icon: const Icon(Icons.man),
                  label: Text(app.t('ছেলে', 'Male'))),
            ],
            selected: {app.femaleVoice},
            onSelectionChanged: (s) =>
                app.update(() => app.femaleVoice = s.first),
          ),
        ]),
        if (photo != null) ...[
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.file(File(photo!),
                height: 190,
                cacheWidth: 900,
                frameBuilder: shimmerFrame,
                width: double.infinity,
                fit: BoxFit.cover),
          ),
          const SizedBox(height: 6),
          Text(
              app.t(
                  'ছবি পেয়েছি (প্রিভিউ)। সত্যিকারের AI ছবি-বিশ্লেষণ এখনো যুক্ত নয় — নিচের তালিকা থেকে মিলিয়ে দেখুন বা টেকনিশিয়ানকে ছবিসহ মেসেজ পাঠান।',
                  'Photo received (preview). Real AI photo analysis is not connected yet — match from the list below or message a technician.'),
              style: TextStyle(color: kMuted, fontSize: 12)),
        ],
        const SizedBox(height: 14),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
                app.t('কিছু পাওয়া যায়নি। অন্য কোড/ব্র্যান্ড চেষ্টা করুন।',
                    'Nothing found. Try another code/brand.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: kMuted)),
          ),
        ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: list.length,
          itemBuilder: (context, i) => FadeSlide(
              delayMs: i * 40,
              child: Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: ExpansionTile(
                  leading: CircleAvatar(
                      backgroundColor: kPurple.withOpacity(.25),
                      child: Icon(Icons.build_circle, color: kCyan)),
                  title: Text('${list[i].cat} • ${list[i].code}',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text('${list[i].title}\n${list[i].brand}',
                      style: TextStyle(color: kMuted, fontSize: 12)),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        '${app.t('সম্ভাব্য কারণ', 'Possible cause')}: ${list[i].cause}'),
                    const SizedBox(height: 8),
                    Text('${app.t('সমাধান', 'Fix')}: ${list[i].fix}',
                        style: const TextStyle(color: Colors.white70)),
                    const SizedBox(height: 12),
                    Row(children: [
                      FilledButton.icon(
                        icon: Icon(speaking ? Icons.stop : Icons.volume_up),
                        label: Text(app.t('ভয়েসে শুনুন', 'Listen')),
                        onPressed: () async {
                          if (speaking) {
                            await tts.stop();
                            setState(() => speaking = false);
                          } else {
                            speak(list[i]);
                          }
                        },
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.handyman),
                        label: Text(
                            app.t('টেকনিশিয়ান বুক করুন', 'Book technician')),
                        onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => const BookingPage())),
                      ),
                    ]),
                  ],
                ),
              )),
        ),
        Text(
            app.t(
                'নোট: এটি অফলাইন জ্ঞানভাণ্ডারভিত্তিক ডেমো AI। ভয়েস ফোনের TTS দিয়ে চলে; মেয়ে/ছেলে কণ্ঠ পিচ বদলে করা হয়, ফোনে বাংলা ভয়েস না থাকলে ইংরেজিতে শোনাতে পারে।',
                'Note: offline knowledge-base demo AI. Voice uses phone TTS; female/male is pitch-based.'),
            style: TextStyle(color: kMuted, fontSize: 12)),
      ]),
    );
  }
}

// ---------------- Feed ----------------
const reactions = ['👍', '❤️', '😂', '😮', '😢'];

class FeedPage extends StatelessWidget {
  const FeedPage({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: kPurple,
        icon: const Icon(Icons.add_a_photo),
        label: Text(app.t('পোস্ট করুন', 'Create post')),
        onPressed: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => const CreatePostPage())),
      ),
      body: Builder(builder: (context) {
        final visible = [
          for (final p in app.posts)
            if (!app.hiddenPosts.contains(p)) p
        ];
        return CustomScrollView(
          cacheExtent: 600,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              sliver: SliverToBoxAdapter(
                child: Column(children: [
                  const BannerSlot(section: 'feed'),
                  Card(
                      child: ListTile(
                    leading: avatar(app.name, path: app.avatarPath),
                    title: Text(
                        app.t('আজ কী কাজ করলেন, ${app.name}?',
                            "What's on your mind, ${app.name}?"),
                        style: TextStyle(color: kMuted)),
                    onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const CreatePostPage())),
                  )),
                  const SizedBox(height: 12),
                ]),
              ),
            ),
            // Lazy: only on-screen (+cache) posts are built.
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.builder(
                itemCount: visible.length,
                itemBuilder: (_, i) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(children: [
                    FadeSlide(
                        delayMs: i * 60, child: PostCard(post: visible[i])),
                    if (i == 0) ...[
                      const SizedBox(height: 12),
                      const AdSlot(slot: 'feed'),
                    ],
                  ]),
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 70)),
          ],
        );
      }),
    );
  }
}

class PostCard extends StatelessWidget {
  final Post post;
  const PostCard({super.key, required this.post});
  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ListTile(
          leading: avatar(post.author, path: post.mine ? app.avatarPath : null),
          title: Text(post.author,
              style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text('${post.role} • ${post.time}',
              style: TextStyle(color: kMuted, fontSize: 12)),
          trailing: Icon(Icons.more_horiz, color: kMuted),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(post.caption, style: const TextStyle(fontSize: 15)),
        ),
        const SizedBox(height: 12),
        if (post.imagePath != null)
          Image.file(File(post.imagePath!),
              height: 220,
              width: double.infinity,
              fit: BoxFit.cover,
              cacheWidth: 900,
              frameBuilder: shimmerFrame)
        else
          Container(
            height: 200,
            width: double.infinity,
            decoration: BoxDecoration(
                gradient: LinearGradient(
                    colors: post.grad,
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight)),
            child: Icon(post.icon, size: 90, color: Colors.white70),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(children: [
            Text('${post.myReaction ?? '👍'} ${post.likes}',
                style: TextStyle(color: kMuted)),
            const Spacer(),
            Text(
                app.t(
                    '${post.comments.length}টি মন্তব্য • ${post.shares} শেয়ার',
                    '${post.comments.length} comments • ${post.shares} shares'),
                style: TextStyle(color: kMuted, fontSize: 12)),
          ]),
        ),
        const Divider(height: 1, color: Color(0xFF2A3468)),
        Row(children: [
          Expanded(
              child: _action(
            post.myReaction ?? '👍',
            post.myReaction == null
                ? app.t('লাইক', 'Like')
                : app.t('রিঅ্যাকশন', 'Reacted'),
            () => _pickReaction(context),
            active: post.myReaction != null,
          )),
          Expanded(
              child: _action(
                  '💬', app.t('মন্তব্য', 'Comment'), () => _comments(context))),
          Expanded(
              child: _action('↗', app.t('শেয়ার', 'Share'), () {
            app.update(() => post.shares++);
            showDialog(
              context: context,
              builder: (_) => AlertDialog(
                backgroundColor: kSurface,
                title: Text(app.t('পোস্ট শেয়ার', 'Share post')),
                content: Text('${post.author}: ${post.caption}\n\n'
                    '${app.t('ডেমো: আসল শেয়ার সার্ভার যুক্ত হলে কাজ করবে।', 'Demo: real sharing works after server connects.')}'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(app.t('ঠিক আছে', 'OK'))),
                ],
              ),
            );
          })),
        ]),
      ]),
    );
  }

  Widget _action(String emoji, String label, VoidCallback onTap,
          {bool active = false}) =>
      TextButton(
        onPressed: onTap,
        child: Text('$emoji $label',
            style: TextStyle(
                color: active ? kCyan : kMuted, fontWeight: FontWeight.w700)),
      );

  void _pickReaction(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: kSurface,
      builder: (_) => Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (final r in reactions)
              InkWell(
                borderRadius: BorderRadius.circular(40),
                onTap: () {
                  app.update(() {
                    if (post.myReaction == null) post.likes++;
                    post.myReaction = r;
                  });
                  Navigator.pop(context);
                },
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: .4, end: 1),
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.elasticOut,
                  builder: (_, v, c) => Transform.scale(scale: v, child: c),
                  child: Text(r, style: const TextStyle(fontSize: 40)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _comments(BuildContext context) {
    final c = TextEditingController();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: kSurface,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 16,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(app.t('মন্তব্যসমূহ', 'Comments'),
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            if (post.comments.isEmpty)
              Text(
                  app.t('এখনো মন্তব্য নেই। প্রথম মন্তব্য করুন!',
                      'No comments yet. Be the first!'),
                  style: TextStyle(color: kMuted)),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: post.comments.length,
                itemBuilder: (_, i) => ListTile(
                  leading: avatar(post.comments[i]),
                  title: Text(post.comments[i]),
                  dense: true,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                  child: TextField(
                controller: c,
                decoration: InputDecoration(
                    hintText: app.t('মন্তব্য লিখুন...', 'Write a comment...')),
              )),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () {
                  if (c.text.trim().isEmpty) return;
                  app.update(() => post.comments.add(c.text.trim()));
                  setS(() {});
                  c.clear();
                },
                child: const Icon(Icons.send),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

class CreatePostPage extends StatefulWidget {
  const CreatePostPage({super.key});
  @override
  State<CreatePostPage> createState() => _CreatePostPageState();
}

class _CreatePostPageState extends State<CreatePostPage> {
  final c = TextEditingController();
  String? photo;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(app.t('নতুন পোস্ট', 'Create Post'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: avatar(app.name, path: app.avatarPath),
          title: Text(app.name,
              style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text(app.role == 'technician'
              ? app.t('টেকনিশিয়ান', 'Technician')
              : app.t('ইউজার', 'User')),
        ),
        TextField(
          controller: c,
          maxLines: 5,
          decoration: InputDecoration(
              hintText: app.t('আপনার কাজ/অভিজ্ঞতা লিখুন...',
                  'Write about your work/experience...')),
        ),
        const SizedBox(height: 14),
        if (photo != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.file(File(photo!),
                height: 220,
                width: double.infinity,
                fit: BoxFit.cover,
                cacheWidth: 900,
                frameBuilder: shimmerFrame),
          ),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          icon: const Icon(Icons.photo_library),
          label: Text(app.t('ছবি যোগ করুন', 'Add photo')),
          onPressed: () async {
            final p = await pickPhoto(context);
            if (p != null) setState(() => photo = p);
          },
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          icon: const Icon(Icons.send),
          label: Text(app.t('পোস্ট করুন', 'Post')),
          onPressed: () {
            if (c.text.trim().isEmpty && photo == null) {
              snack(
                  context,
                  app.t('কিছু লিখুন বা ছবি দিন',
                      'Write something or add a photo'));
              return;
            }
            app.update(() => app.posts.insert(
                0,
                Post(
                    app.name,
                    app.role == 'technician' ? 'টেকনিশিয়ান' : 'ইউজার',
                    app.t('এইমাত্র', 'Just now'),
                    c.text.trim().isEmpty ? '📷' : c.text.trim(),
                    Icons.handyman,
                    [kPurple, kCyan],
                    mine: true,
                    imagePath: photo)));
            Navigator.pop(context);
            snack(context, app.t('পোস্ট হয়েছে (ডেমো)', 'Posted (demo)'));
          },
        ),
      ]),
    );
  }
}

// ---------------- Messenger ----------------
class MessengerPage extends StatelessWidget {
  const MessengerPage({super.key});
  @override
  Widget build(BuildContext context) {
    return CustomScrollView(cacheExtent: 600, slivers: [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        sliver: SliverList.list(children: [
          const BannerSlot(section: 'messenger'),
          if (app.showNewUserBanner)
            FadeSlide(
                child: Card(
              color: const Color(0xFF123524),
              child: ListTile(
                leading:
                    const Icon(Icons.celebration, color: Color(0xFF4ADE80)),
                title: Text(
                    app.t('নতুন ইউজার যোগ দিয়েছেন!', 'A new user joined!')),
                subtitle: Text(app.t(
                    'তানভীর আহমেদ (টেকনিশিয়ান, উত্তরা) টেকসেবায় এসেছেন। স্বাগত জানান!',
                    'Tanvir Ahmed (Technician, Uttara) joined TechSeba. Say hello!')),
                trailing: IconButton(
                  icon: Icon(Icons.close, color: kMuted),
                  onPressed: () =>
                      app.update(() => app.showNewUserBanner = false),
                ),
              ),
            )),
          if (app.requests.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
                app.t('ফ্রেন্ড রিকোয়েস্ট (${app.requests.length})',
                    'Friend Requests (${app.requests.length})'),
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            for (final r in List.of(app.requests))
              Card(
                  child: ListTile(
                leading: avatar(r.$1),
                title: Text(r.$1,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(r.$2, style: TextStyle(color: kMuted)),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  FilledButton(
                    onPressed: () => app.update(() {
                      app.requests.remove(r);
                      app.friends++;
                    }),
                    child: Text(app.t('গ্রহণ', 'Accept')),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton(
                    onPressed: () => app.update(() => app.requests.remove(r)),
                    child: Text(app.t('বাদ', 'Reject')),
                  ),
                ]),
              )),
          ],
          const SizedBox(height: 14),
          Text(app.t('চ্যাট ও গ্রুপ', 'Chats & Groups'),
              style:
                  const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
        ]),
      ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        sliver: SliverList.builder(
          itemCount: app.chats.length,
          itemBuilder: (context, i) => FadeSlide(
              delayMs: i * 50,
              child: Card(
                  child: ListTile(
                leading: Stack(children: [
                  avatar(app.chats[i].name),
                  if (app.chats[i].online)
                    const Positioned(
                      right: 0,
                      bottom: 0,
                      child: Icon(Icons.circle,
                          size: 13, color: Color(0xFF22C55E)),
                    ),
                ]),
                title: Row(children: [
                  Expanded(
                      child: Text(app.chats[i].name,
                          style: const TextStyle(fontWeight: FontWeight.w700))),
                  Text(app.chats[i].time,
                      style: TextStyle(color: kMuted, fontSize: 11)),
                ]),
                subtitle: Text('${app.chats[i].role} • ${app.chats[i].last}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: kMuted)),
                trailing: app.chats[i].unread > 0
                    ? Badge(label: Text('${app.chats[i].unread}'))
                    : (app.chats[i].group
                        ? Icon(Icons.groups, color: kMuted)
                        : null),
                onTap: () {
                  app.update(() => app.chats[i].unread = 0);
                  Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => ChatPage(chat: app.chats[i])));
                },
              ))),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        sliver: SliverToBoxAdapter(
          child: Text(
              app.t('ডেমো চ্যাট: সার্ভার যুক্ত হলে আসল মেসেজ যাবে।',
                  'Demo chat: real messaging after server connects.'),
              style: TextStyle(color: kMuted, fontSize: 12)),
        ),
      ),
    ]);
  }
}

class ChatPage extends StatefulWidget {
  final Chat chat;
  const ChatPage({super.key, required this.chat});
  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final c = TextEditingController();
  void send() {
    if (c.text.trim().isEmpty) return;
    playSound('message');
    setState(() {
      widget.chat.msgs.add((true, c.text.trim()));
      widget.chat.last = c.text.trim();
      c.clear();
    });
    app.persistSoon();
    Future.delayed(const Duration(seconds: 1), () {
      if (!mounted) return;
      setState(() => widget.chat.msgs.add((
            false,
            app.t('ধন্যবাদ! (ডেমো অটো-রিপ্লাই)', 'Thanks! (demo auto-reply)')
          )));
      app.persistSoon();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          avatar(widget.chat.name, r: 18),
          const SizedBox(width: 10),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(widget.chat.name,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w800)),
                Text(
                    widget.chat.online
                        ? app.t('অনলাইন', 'Online')
                        : widget.chat.role,
                    style: TextStyle(color: kMuted, fontSize: 11)),
              ])),
        ]),
        actions: [
          IconButton(
              icon: Icon(Icons.call, color: kCyan),
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) =>
                          CallPage(name: widget.chat.name, video: false)))),
          IconButton(
              icon: Icon(Icons.videocam, color: kCyan),
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) =>
                          CallPage(name: widget.chat.name, video: true)))),
        ],
      ),
      body: Column(children: [
        Expanded(
            child: ListView.builder(
          padding: const EdgeInsets.all(16),
          cacheExtent: 600,
          itemCount: widget.chat.msgs.length,
          itemBuilder: (context, i) {
            final m = widget.chat.msgs[i];
            return Align(
              alignment: m.$1 ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                constraints: BoxConstraints(
                    maxWidth: MediaQuery.of(context).size.width * .75),
                decoration: BoxDecoration(
                  gradient: m.$1
                      ? LinearGradient(colors: [kPurple, const Color(0xFF6D28D9)])
                      : null,
                  color: m.$1 ? null : kCard,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Text(m.$2),
              ),
            );
          },
        )),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
          child: Row(children: [
            Expanded(
                child: TextField(
              controller: c,
              onSubmitted: (_) => send(),
              decoration: InputDecoration(
                  hintText: app.t('মেসেজ লিখুন...', 'Type a message...')),
            )),
            const SizedBox(width: 8),
            FilledButton(onPressed: send, child: const Icon(Icons.send)),
          ]),
        ),
      ]),
    );
  }
}

class CallPage extends StatelessWidget {
  final String name;
  final bool video;
  const CallPage({super.key, required this.name, required this.video});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
            gradient: LinearGradient(
                colors: [const Color(0xFF1E1B4B), kBg],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter)),
        child: SafeArea(
          child: Column(children: [
            const SizedBox(height: 60),
            avatar(name, r: 56),
            const SizedBox(height: 18),
            Text(name,
                style:
                    const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            Text(
                video
                    ? app.t(
                        'ভিডিও কল (ডেমো স্ক্রিন)', 'Video call (demo screen)')
                    : app.t(
                        'অডিও কল (ডেমো স্ক্রিন)', 'Audio call (demo screen)'),
                style: TextStyle(color: kMuted)),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                  app.t(
                      'সত্যিকারের কল এখনো যুক্ত নয় — LiveKit/সার্ভার সেটআপ হলে এই স্ক্রিন দিয়েই কল হবে।',
                      'Real calling is not connected yet — this screen will host calls after LiveKit/server setup.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: kMuted, fontSize: 12)),
            ),
            if (video) ...[
              const SizedBox(height: 24),
              Container(
                width: 130,
                height: 180,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  gradient: LinearGradient(colors: [kPurple, kCyan]),
                ),
                child: const Icon(Icons.videocam_off,
                    size: 40, color: Colors.white70),
              ),
            ],
            const Spacer(),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              _callBtn(Icons.mic_off, kCard,
                  () => snack(context, app.t('ডেমো বাটন', 'Demo button'))),
              _callBtn(Icons.call_end, const Color(0xFFDC2626),
                  () => Navigator.pop(context),
                  big: true),
              _callBtn(video ? Icons.videocam_off : Icons.volume_up, kCard,
                  () => snack(context, app.t('ডেমো বাটন', 'Demo button'))),
            ]),
            const SizedBox(height: 48),
          ]),
        ),
      ),
    );
  }

  Widget _callBtn(IconData icon, Color bg, VoidCallback onTap,
          {bool big = false}) =>
      InkWell(
        borderRadius: BorderRadius.circular(50),
        onTap: onTap,
        child: Container(
          width: big ? 76 : 60,
          height: big ? 76 : 60,
          decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
          child: Icon(icon, size: big ? 34 : 26, color: Colors.white),
        ),
      );
}

// ---------------- Shop / Service ----------------
class ShopPage extends StatelessWidget {
  const ShopPage({super.key});
  @override
  Widget build(BuildContext context) {
    final techs = <(String, String, String)>[
      ('রফিকুল ইসলাম', 'AC বিশেষজ্ঞ • মিরপুর', '★ ৪.৯ (২৩১ কাজ)'),
      ('কামাল হোসেন', 'ওয়াশিং/ফ্রিজ • উত্তরা', '★ ৪.৮ (১৮৭ কাজ)'),
      ('আরিফুল হক', 'IPS/ইলেকট্রিক • ধানমন্ডি', '★ ৪.৯ (১৫৪ কাজ)'),
    ];
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: kPurple,
        icon: Badge(
            isLabelVisible: app.cart.isNotEmpty,
            label: Text('${app.cart.length}'),
            child: const Icon(Icons.shopping_cart)),
        label: Text(app.t('কার্ট', 'Cart')),
        onPressed: () => _cartSheet(context),
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const BannerSlot(section: 'shop'),
        FilledButton.icon(
          icon: const Icon(Icons.event_available),
          label: Text(app.t('সার্ভিস বুকিং করুন', 'Book a Service')),
          onPressed: () => Navigator.push(
              context, MaterialPageRoute(builder: (_) => const BookingPage())),
        ),
        const SizedBox(height: 18),
        Text(app.t('টেকনিশিয়ান সার্ভিস প্রোফাইল', 'Technician Profiles'),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        SizedBox(
          height: 168,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: techs.length,
            itemBuilder: (context, ti) {
              final t = techs[ti];
              return Container(
                width: 190,
                margin: const EdgeInsets.only(right: 12),
                child: Card(
                    child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(children: [
                    avatar(t.$1, r: 26),
                    const SizedBox(height: 8),
                    Text(t.$1,
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text(t.$2, style: TextStyle(color: kMuted, fontSize: 12)),
                    Text(t.$3,
                        style: const TextStyle(
                            color: Color(0xFFFBBF24), fontSize: 12)),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => const BookingPage())),
                      child: Text(app.t('বুক করুন', 'Book')),
                    ),
                  ]),
                )),
              );
            },
          ),
        ),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(
              child: Text(app.t('বিক্রির জন্য পণ্য', 'Items for Sale'),
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w800))),
          TextButton.icon(
            icon: const Icon(Icons.add),
            label: Text(app.t('পণ্য যোগ করুন', 'Add item')),
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const AddItemPage())),
          ),
        ]),
        const SizedBox(height: 8),
        ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: app.products.length,
          itemBuilder: (c, i) => _productCard(c, app.products[i]),
        ),
        const SizedBox(height: 8),
        const AdSlot(slot: 'shop'),
        const SizedBox(height: 16),
        Text(app.t('স্পেয়ার পার্টস কিনুন', 'Buy Spare Parts'),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: app.parts.length,
          itemBuilder: (c, i) => _productCard(c, app.parts[i]),
        ),
        const SizedBox(height: 80),
      ]),
    );
  }

  Widget _productCard(BuildContext context, Product p) => Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: ListTile(
          leading: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                gradient: LinearGradient(colors: [kPurple, kCyan]),
                borderRadius: BorderRadius.circular(14)),
            child: Icon(p.icon, color: Colors.white),
          ),
          title:
              Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(
              '${p.details}\n${app.t('বিক্রেতা', 'Seller')}: ${p.seller}',
              style: TextStyle(color: kMuted, fontSize: 12)),
          isThreeLine: true,
          trailing:
              Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Text('৳${p.price}',
                style: TextStyle(
                    color: kCyan, fontWeight: FontWeight.w900, fontSize: 15)),
            const SizedBox(height: 4),
            InkWell(
              onTap: () {
                app.update(() => app.cart.add(p));
                snack(context,
                    app.t('কার্টে যোগ হয়েছে (ডেমো)', 'Added to cart (demo)'));
              },
              child: Icon(Icons.add_shopping_cart, color: kPurple),
            ),
          ]),
        ),
      );

  void _cartSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: kSurface,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final total = app.cart.fold(0, (s, p) => s + p.price);
          return Padding(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(app.t('আপনার কার্ট', 'Your Cart'),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w900)),
              const SizedBox(height: 12),
              if (app.cart.isEmpty)
                Text(app.t('কার্ট খালি', 'Cart is empty'),
                    style: TextStyle(color: kMuted)),
              for (final p in List.of(app.cart))
                ListTile(
                  dense: true,
                  title: Text(p.name),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('৳${p.price}', style: TextStyle(color: kCyan)),
                    IconButton(
                      icon: Icon(Icons.delete, color: kMuted, size: 18),
                      onPressed: () =>
                          setS(() => app.update(() => app.cart.remove(p))),
                    ),
                  ]),
                ),
              const Divider(color: Color(0xFF2A3468)),
              Row(children: [
                Text(app.t('মোট', 'Total'),
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                const Spacer(),
                Text('৳$total',
                    style: TextStyle(
                        color: kCyan,
                        fontSize: 18,
                        fontWeight: FontWeight.w900)),
              ]),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: app.cart.isEmpty
                    ? null
                    : () {
                        app.update(() {
                          app.orders++;
                          app.cart.clear();
                        });
                        Navigator.pop(ctx);
                        snack(
                            context,
                            app.t(
                                'অর্ডার হয়েছে (ডেমো — পেমেন্ট/ডেলিভারি সার্ভার যুক্ত হলে আসল হবে)',
                                'Order placed (demo — payment/delivery after server)'));
                      },
                child: Text(app.t('অর্ডার করুন', 'Place Order')),
              ),
            ]),
          );
        },
      ),
    );
  }
}

class AddItemPage extends StatefulWidget {
  const AddItemPage({super.key});
  @override
  State<AddItemPage> createState() => _AddItemPageState();
}

class _AddItemPageState extends State<AddItemPage> {
  final nameC = TextEditingController();
  final priceC = TextEditingController();
  final detC = TextEditingController();
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(app.t('পণ্য বিক্রি করুন', 'Sell an Item'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
            controller: nameC,
            decoration: InputDecoration(
                labelText: app.t('পণ্যের নাম', 'Item name'),
                prefixIcon: const Icon(Icons.inventory_2))),
        const SizedBox(height: 12),
        TextField(
            controller: priceC,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
                labelText: app.t('দাম (টাকা)', 'Price (BDT)'),
                prefixIcon: const Icon(Icons.payments))),
        const SizedBox(height: 12),
        TextField(
            controller: detC,
            maxLines: 3,
            decoration: InputDecoration(
                labelText: app.t('বিস্তারিত বিবরণ', 'Details'),
                prefixIcon: const Icon(Icons.description))),
        const SizedBox(height: 20),
        FilledButton.icon(
          icon: const Icon(Icons.publish),
          label: Text(app.t('বিক্রির জন্য পোস্ট করুন', 'Post for Sale')),
          onPressed: () {
            final price = int.tryParse(priceC.text.trim()) ?? 0;
            if (nameC.text.trim().isEmpty || price <= 0) {
              snack(context,
                  app.t('নাম ও সঠিক দাম দিন', 'Enter name and valid price'));
              return;
            }
            app.update(() => app.products.insert(
                0,
                Product(nameC.text.trim(), price, detC.text.trim(), app.name,
                    Icons.sell)));
            Navigator.pop(context);
            snack(
                context, app.t('পণ্য যোগ হয়েছে (ডেমো)', 'Item added (demo)'));
          },
        ),
      ]),
    );
  }
}

class BookingPage extends StatefulWidget {
  final bool emergency;
  const BookingPage({super.key, this.emergency = false});
  @override
  State<BookingPage> createState() => _BookingPageState();
}

class _BookingPageState extends State<BookingPage> {
  String appliance = 'AC';
  final problemC = TextEditingController();
  final addrC = TextEditingController();
  final phoneC = TextEditingController();
  final dateC = TextEditingController();
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.emergency
              ? app.t('জরুরি বুকিং', 'Emergency Booking')
              : app.t('সার্ভিস বুকিং', 'Service Booking'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (widget.emergency)
          Card(
            color: const Color(0xFF3A1010),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                  app.t(
                      'জরুরি সার্ভিস: কাছের টেকনিশিয়ানকে আগে জানানো হবে (ডেমো)।',
                      'Emergency: nearest technician will be notified first (demo).'),
                  style: const TextStyle(color: Color(0xFFFCA5A5))),
            ),
          ),
        const SizedBox(height: 10),
        Text(app.t('কোন যন্ত্র?', 'Which appliance?'),
            style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          for (final a in [
            'AC',
            'Fridge',
            'Washing',
            'Microwave',
            'IPS/Inverter',
            'Non-Inverter',
            'অন্যান্য'
          ])
            ChoiceChip(
              label: Text(a),
              selected: appliance == a,
              selectedColor: kPurple,
              onSelected: (_) => setState(() => appliance = a),
            ),
        ]),
        const SizedBox(height: 16),
        TextField(
            controller: problemC,
            maxLines: 3,
            decoration: InputDecoration(
                labelText: app.t('সমস্যা লিখুন', 'Describe the problem'),
                prefixIcon: const Icon(Icons.report_problem))),
        const SizedBox(height: 12),
        TextField(
            controller: addrC,
            decoration: InputDecoration(
                labelText: app.t('ঠিকানা', 'Address'),
                prefixIcon: const Icon(Icons.home))),
        const SizedBox(height: 12),
        TextField(
            controller: phoneC,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(
                labelText: app.t('মোবাইল নম্বর', 'Mobile number'),
                prefixIcon: const Icon(Icons.phone))),
        const SizedBox(height: 12),
        TextField(
            controller: dateC,
            decoration: InputDecoration(
                labelText: app.t('কবে আসবে? (যেমন: আগামীকাল সকাল ১০টা)',
                    'Preferred time (e.g. tomorrow 10am)'),
                prefixIcon: const Icon(Icons.schedule))),
        const SizedBox(height: 20),
        FilledButton.icon(
          icon: const Icon(Icons.check_circle),
          label: Text(app.t('বুকিং নিশ্চিত করুন', 'Confirm Booking')),
          onPressed: () {
            if (problemC.text.trim().isEmpty ||
                addrC.text.trim().isEmpty ||
                phoneC.text.trim().isEmpty) {
              snack(
                  context,
                  app.t('সমস্যা, ঠিকানা ও নম্বর দিন',
                      'Enter problem, address and phone'));
              return;
            }
            app.update(() => app.bookings++);
            Navigator.pop(context);
            snack(
                context,
                app.t('বুকিং হয়েছে (ডেমো) — টেকনিশিয়ান শীঘ্রই কল করবেন।',
                    'Booked (demo) — technician will call soon.'));
          },
        ),
      ]),
    );
  }
}

// ---------------- Profile ----------------
class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});
  @override
  Widget build(BuildContext context) {
    final mine = app.posts.where((p) => p.mine).toList();
    return ListView(children: [
      const Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: BannerSlot(section: 'profile')),
      Stack(clipBehavior: Clip.none, children: [
        Container(
          height: 170,
          width: double.infinity,
          decoration: BoxDecoration(
            gradient: app.coverPath == null
                ? const LinearGradient(
                    colors: [Color(0xFF4C1D95), Color(0xFF0E7490)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight)
                : null,
            image: app.coverPath != null
                ? DecorationImage(
                    image: FileImage(File(app.coverPath!)), fit: BoxFit.cover)
                : null,
          ),
          child: const Icon(Icons.handyman, size: 70, color: Colors.white24),
        ),
        Positioned(
          right: 12,
          top: 12,
          child: IconButton.filled(
            icon: const Icon(Icons.photo_camera, size: 18),
            onPressed: () async {
              final p = await pickPhoto(context);
              if (p != null) app.update(() => app.coverPath = p);
            },
          ),
        ),
        Positioned(
          left: 16,
          bottom: -42,
          child: Stack(children: [
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: kBg, shape: BoxShape.circle),
              child: avatar(app.name, r: 44, path: app.avatarPath),
            ),
            Positioned(
              right: 0,
              bottom: 0,
              child: InkWell(
                onTap: () async {
                  final p = await pickPhoto(context);
                  if (p != null) app.update(() => app.avatarPath = p);
                },
                child: CircleAvatar(
                    radius: 15,
                    backgroundColor: kPurple,
                    child: const Icon(Icons.photo_camera, size: 15)),
              ),
            ),
          ]),
        ),
      ]),
      const SizedBox(height: 52),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text(app.name,
                    style: const TextStyle(
                        fontSize: 24, fontWeight: FontWeight.w900))),
            OutlinedButton.icon(
              icon: const Icon(Icons.edit, size: 16),
              label: Text(app.t('এডিট', 'Edit')),
              onPressed: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const EditProfilePage())),
            ),
          ]),
          Text(app.bio, style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 10),
          _info(Icons.work, app.work),
          _info(Icons.location_on, app.location),
          _info(Icons.cake, '${app.t('বয়স', 'Age')}: ${app.age}'),
          _info(Icons.workspace_premium,
              '${app.t('অভিজ্ঞতা', 'Experience')}: ${app.experience}'),
          _info(Icons.email, app.email),
          const SizedBox(height: 12),
          Row(children: [
            _miniStat('${app.friends}', app.t('বন্ধু', 'Friends')),
            _miniStat('${mine.length}', app.t('আমার পোস্ট', 'My posts')),
            _miniStat('${app.bookings}', app.t('বুকিং', 'Bookings')),
          ]),
          const SizedBox(height: 14),
          Card(
            color: const Color(0xFF1B1440),
            child: ListTile(
              leading: Icon(Icons.card_giftcard, color: kPink),
              title: Text(
                  '${app.t('রেফার কোড', 'Refer code')}: ${app.referCode}',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(app.t(
                  'বন্ধুদের আমন্ত্রণ জানান, দুজনেই অফার পাবেন (ডেমো)।',
                  'Invite friends, both get offers (demo).')),
              trailing: IconButton(
                icon: Icon(Icons.share, color: kCyan),
                onPressed: () => showDialog(
                  context: context,
                  builder: (_) => AlertDialog(
                    backgroundColor: kSurface,
                    title: Text(app.t('শেয়ার করুন', 'Share')),
                    content: Text(app.t(
                        'টেকসেবা অ্যাপে যোগ দিন! আমার রেফার কোড: ${app.referCode}',
                        'Join TechSeba! My refer code: ${app.referCode}')),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: Text(app.t('ঠিক আছে', 'OK'))),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          const OwnerPromo(),
          const SizedBox(height: 12),
          const AdSlot(slot: 'profile'),
          const SizedBox(height: 16),
          Text(app.t('আমার পোস্টসমূহ', 'My Posts'),
              style:
                  const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          if (mine.isEmpty)
            Text(
                app.t('এখনো পোস্ট করেননি। ফিড থেকে প্রথম পোস্ট করুন!',
                    'No posts yet. Create your first post from Feed!'),
                style: TextStyle(color: kMuted)),
          for (final p in mine) ...[
            PostCard(post: p),
            const SizedBox(height: 12),
          ],
          const SizedBox(height: 24),
        ]),
      ),
    ]);
  }

  Widget _info(IconData icon, String v) => Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Row(children: [
          Icon(icon, size: 17, color: kCyan),
          const SizedBox(width: 8),
          Expanded(child: Text(v, style: TextStyle(color: kMuted))),
        ]),
      );

  Widget _miniStat(String v, String label) => Expanded(
        child: Card(
            child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(children: [
            Text(v,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            Text(label, style: TextStyle(color: kMuted, fontSize: 11)),
          ]),
        )),
      );
}

class EditProfilePage extends StatefulWidget {
  const EditProfilePage({super.key});
  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  late final nameC = TextEditingController(text: app.name);
  late final bioC = TextEditingController(text: app.bio);
  late final workC = TextEditingController(text: app.work);
  late final locC = TextEditingController(text: app.location);
  late final ageC = TextEditingController(text: app.age);
  late final expC = TextEditingController(text: app.experience);

  Widget field(TextEditingController c, String label, IconData icon,
          {int lines = 1}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
            controller: c,
            maxLines: lines,
            decoration:
                InputDecoration(labelText: label, prefixIcon: Icon(icon))),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(app.t('প্রোফাইল এডিট', 'Edit Profile'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        field(nameC, app.t('নাম', 'Name'), Icons.badge),
        field(bioC, app.t('বায়ো', 'Bio'), Icons.info, lines: 2),
        field(workC, app.t('কাজ / পেশা', 'Work'), Icons.work),
        field(locC, app.t('এলাকা / লোকেশন', 'Location'), Icons.location_on),
        field(ageC, app.t('বয়স', 'Age'), Icons.cake),
        field(expC, app.t('অভিজ্ঞতা', 'Experience'), Icons.workspace_premium),
        const SizedBox(height: 8),
        FilledButton.icon(
          icon: const Icon(Icons.save),
          label: Text(app.t('সেভ করুন', 'Save')),
          onPressed: () {
            app.update(() {
              app.name = nameC.text.trim();
              app.bio = bioC.text.trim();
              app.work = workC.text.trim();
              app.location = locC.text.trim();
              app.age = ageC.text.trim();
              app.experience = expC.text.trim();
            });
            Navigator.pop(context);
            snack(context,
                app.t('প্রোফাইল সেভ হয়েছে (ডেমো)', 'Profile saved (demo)'));
          },
        ),
      ]),
    );
  }
}

// ---------------- Settings & Admin ----------------
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(app.t('সেটিংস', 'Settings'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
            child: SwitchListTile(
          secondary: Icon(Icons.language, color: kCyan),
          title: const Text('বাংলা / English'),
          subtitle: Text(app.bn ? 'বাংলা চালু' : 'English on'),
          value: app.bn,
          onChanged: (v) => app.update(() => app.bn = v),
        )),
        Card(
            child: SwitchListTile(
          secondary: Icon(Icons.record_voice_over, color: kCyan),
          title: Text(app.t('AI ভয়েস: মেয়ে কণ্ঠ', 'AI voice: female')),
          subtitle: Text(app.t('বন্ধ করলে ছেলে কণ্ঠ (পিচ বদলে)',
              'Off = male voice (pitch-based)')),
          value: app.femaleVoice,
          onChanged: (v) => app.update(() => app.femaleVoice = v),
        )),
        if (app.isAdmin)
          Card(
            color: const Color(0xFF1B1440),
            child: ListTile(
              leading: Icon(Icons.admin_panel_settings, color: kPink),
              title: Text(app.t('অ্যাডমিন প্যানেল', 'Admin Panel'),
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(app.t(
                  'বিজ্ঞাপন ও পরিসংখ্যান (ডেমো)', 'Ads & statistics (demo)')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const AdminPanelPage())),
            ),
          ),
        Card(
            child: ListTile(
          leading: Icon(Icons.info_outline, color: kCyan),
          title: Text('${app.appName} v1.0.0 (ডেমো)'),
          subtitle: Text(app.t('সার্ভার, আসল কল ও পেমেন্ট এখনো যুক্ত নয়।',
              'Server, real calls and payment not connected yet.')),
        )),
        Card(
            child: SwitchListTile(
          secondary: Icon(Icons.ring_volume, color: kCyan),
          title: Text(app.t('কল রিংটোন', 'Call ringtone')),
          value: app.soundRingtone,
          onChanged: (v) => app.update(() => app.soundRingtone = v),
        )),
        Card(
            child: SwitchListTile(
          secondary: Icon(Icons.message, color: kCyan),
          title: Text(app.t('মেসেজ সাউন্ড', 'Message sound')),
          value: app.soundMessage,
          onChanged: (v) => app.update(() => app.soundMessage = v),
        )),
        Card(
            child: SwitchListTile(
          secondary: Icon(Icons.notifications, color: kCyan),
          title: Text(app.t('নোটিফিকেশন সাউন্ড', 'Notification sound')),
          value: app.soundNotification,
          onChanged: (v) => app.update(() => app.soundNotification = v),
        )),
        Card(
            child: ListTile(
          leading: Icon(Icons.system_update, color: kCyan),
          title: Text(app.t('আপডেট চেক করুন', 'Check for update')),
          subtitle: Text(
              app.t('বর্তমান ভার্সন 1.0.0 (1)', 'Current version 1.0.0 (1)')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => checkUpdate(context, manual: true),
        )),
        const SizedBox(height: 16),
        const DeveloperCredit(),
        const SizedBox(height: 16),
        FilledButton.icon(
          style:
              FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
          icon: const Icon(Icons.logout),
          label: Text(app.t('লগআউট', 'Logout')),
          onPressed: () {
            Navigator.pop(context);
            app.update(() => app.loggedIn = false);
          },
        ),
      ]),
    );
  }
}

// ---------------- Admin Panel (CART3R-style, demo/local) ----------------
const appIcons = <IconData>[
  Icons.handyman,
  Icons.engineering,
  Icons.build_circle,
  Icons.ac_unit,
  Icons.electrical_services,
  Icons.home_repair_service,
  Icons.settings,
  Icons.star,
];
const sectionNames = <String, String>{
  'dashboard': 'ড্যাশবোর্ড',
  'feed': 'ফিড',
  'messenger': 'মেসেঞ্জার',
  'shop': 'শপ/সার্ভিস',
  'profile': 'প্রোফাইল',
};

class BannerSlot extends StatelessWidget {
  final String section;
  const BannerSlot({super.key, required this.section});
  @override
  Widget build(BuildContext context) {
    if (!app.bannerOn || !app.bannerSections.contains(section)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: FadeSlide(
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(colors: [kPurple, kPink, kCyan]),
            boxShadow: [
              BoxShadow(color: kPurple.withOpacity(.45), blurRadius: 18)
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (app.bannerImage != null)
              Image.file(File(app.bannerImage!),
                  height: 150, width: double.infinity, fit: BoxFit.cover),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                const _LiveDot(),
                const SizedBox(width: 8),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(app.bannerTitle,
                          style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w900,
                              color: Colors.white)),
                      if (app.bannerDesc.isNotEmpty)
                        Text(app.bannerDesc,
                            style: const TextStyle(color: Colors.white70)),
                    ])),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: () => app.update(() => app.bannerOn = false),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class DemoUser {
  final String id, name, phone, role, area, lastSeen;
  final bool online;
  final List<(String, String, bool)> jobs; // work, customer, done
  final List<(bool, String)> history; // online?, when
  const DemoUser(this.id, this.name, this.phone, this.role, this.area,
      this.online, this.lastSeen, this.jobs, this.history);
}

const demoUsers = <DemoUser>[
  DemoUser('TS-1001', 'রফিকুল ইসলাম', '01711-000001', 'টেকনিশিয়ান', 'মিরপুর',
      true, 'এখন অনলাইন', [
    ('এসি গ্যাস রিচার্জ', 'সুমাইয়া আক্তার', true),
    ('এসি মাস্টার সার্ভিস', 'তানভীর আহমেদ', true),
    ('ফ্রিজ কম্প্রেসর চেক', 'নুসরাত জাহান', false),
  ], [
    (true, 'আজ সকাল ৯:০৫ — অনলাইন হয়েছেন'),
    (false, 'গতকাল রাত ১১:৪০ — অফলাইন হয়েছেন'),
    (true, 'গতকাল সকাল ৮:৩০ — অনলাইন হয়েছেন'),
    (false, 'পরশু রাত ১০:১৫ — অফলাইন হয়েছেন'),
  ]),
  DemoUser('TS-1002', 'কামাল হোসেন', '01822-000002', 'টেকনিশিয়ান', 'উত্তরা',
      true, 'এখন অনলাইন', [
    ('ওয়াশিং মেশিন ড্রেন পাম্প', 'আরিফুল হক', true),
    ('ফ্রিজ গ্যাস রিচার্জ', 'রফিকুল ইসলাম', false),
  ], [
    (true, 'আজ সকাল ১০:২০ — অনলাইন হয়েছেন'),
    (false, 'গতকাল রাত ৯:৫০ — অফলাইন হয়েছেন'),
    (true, 'গতকাল দুপুর ১২:০০ — অনলাইন হয়েছেন'),
  ]),
  DemoUser('TS-1003', 'আরিফুল হক', '01933-000003', 'টেকনিশিয়ান', 'ধানমন্ডি',
      false, '২ ঘণ্টা আগে', [
    ('IPS ব্যাটারি সেটআপ', 'সুমাইয়া আক্তার', true),
    ('ইলেকট্রিক ওয়্যারিং', 'কামাল হোসেন', true),
    ('মাইক্রোওয়েভ মেরামত', 'তানভীর আহমেদ', false),
  ], [
    (false, 'আজ দুপুর ১২:১০ — অফলাইন হয়েছেন'),
    (true, 'আজ সকাল ৭:৪৫ — অনলাইন হয়েছেন'),
    (false, 'গতকাল রাত ১০:৩০ — অফলাইন হয়েছেন'),
  ]),
  DemoUser('TS-2001', 'সুমাইয়া আক্তার', '01644-000004', 'ইউজার', 'মিরপুর',
      true, 'এখন অনলাইন', [
    ('ফ্রিজ মেরামত নিয়েছেন', 'রফিকুল ইসলাম (টেকনিশিয়ান)', true),
  ], [
    (true, 'আজ সকাল ১১:০০ — অনলাইন হয়েছেন'),
    (false, 'গতকাল রাত ১১:০০ — অফলাইন হয়েছেন'),
  ]),
  DemoUser('TS-2002', 'তানভীর আহমেদ', '01555-000005', 'ইউজার', 'উত্তরা', false,
      'গতকাল রাত ৯টা', [
    ('এসি সার্ভিস নিয়েছেন', 'রফিকুল ইসলাম (টেকনিশিয়ান)', true),
    ('ওয়াশিং মেশিন চেক', 'কামাল হোসেন (টেকনিশিয়ান)', false),
  ], [
    (false, 'গতকাল রাত ৯:০৫ — অফলাইন হয়েছেন'),
    (true, 'গতকাল বিকাল ৫:৩০ — অনলাইন হয়েছেন'),
    (false, 'পরশু রাত ১১:২০ — অফলাইন হয়েছেন'),
  ]),
  DemoUser('TS-2003', 'নুসরাত জাহান', '01366-000006', 'ইউজার', 'ধানমন্ডি', true,
      'এখন অনলাইন', [], [
    (true, 'আজ দুপুর ১২:৪৫ — অনলাইন হয়েছেন'),
    (false, 'আজ সকাল ৯:১০ — অফলাইন হয়েছেন'),
    (true, 'আজ সকাল ৮:০০ — অনলাইন হয়েছেন'),
  ]),
];

class AdminPanelPage extends StatefulWidget {
  const AdminPanelPage({super.key});
  @override
  State<AdminPanelPage> createState() => _AdminPanelPageState();
}

class _AdminPanelPageState extends State<AdminPanelPage> {
  final titleC = TextEditingController();
  final descC = TextEditingController();
  final searchC = TextEditingController();
  String sendType = 'ব্যানার';
  String? img;
  String query = '';

  Widget _head(String t) => Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 10),
        child: Text(t,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
      );

  Widget _stat(IconData icon, String v, String label) => Expanded(
        child: Card(
            child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
          child: Column(children: [
            Icon(icon, color: kPurple),
            const SizedBox(height: 6),
            Text(v,
                style:
                    const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
            Text(label,
                textAlign: TextAlign.center,
                style: TextStyle(color: kMuted, fontSize: 11)),
          ]),
        )),
      );

  void _send() {
    if (titleC.text.trim().isEmpty) {
      snack(context, 'শিরোনাম লিখুন');
      return;
    }
    app.update(() {
      app.notices.insert(0, (sendType, titleC.text.trim(), descC.text.trim()));
      if (sendType == 'ব্যানার') {
        app.bannerTitle = titleC.text.trim();
        app.bannerDesc = descC.text.trim();
        app.bannerImage = img;
        app.bannerOn = true;
      }
    });
    playSound('notification');
    snack(context,
        '$sendType পাঠানো হয়েছে (ডেমো — সার্ভার যুক্ত হলে সব ইউজারের ফোনে যাবে)');
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final onlineUsers =
        demoUsers.where((u) => u.online && u.role == 'ইউজার').length;
    final onlineTechs =
        demoUsers.where((u) => u.online && u.role == 'টেকনিশিয়ান').length;
    final q = query.toLowerCase();
    final users = demoUsers
        .where((u) =>
            !app.deletedUsers.contains(u.id) &&
            (q.isEmpty ||
                u.name.contains(query) ||
                u.phone.contains(query) ||
                u.id.toLowerCase().contains(q)))
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('অ্যাডমিন প্যানেল')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          color: const Color(0xFF1B1440),
          child: ListTile(
            leading: Icon(Icons.admin_panel_settings, color: kPink),
            title: const Text('CART3R-স্টাইল অ্যাডমিন (ডেমো)',
                style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: const Text(
                'সব কন্ট্রোল এখন এই ফোনে লাইভ কাজ করে। সার্ভার যুক্ত হলে একই কন্ট্রোল সব ইউজারের ফোনে কার্যকর হবে।'),
          ),
        ),
        _head('পরিসংখ্যান'),
        Row(children: [
          _stat(Icons.people, '${demoUsers.length}', 'মোট ইউজার/টেকনিশিয়ান'),
          const SizedBox(width: 8),
          _stat(Icons.circle, '$onlineUsers', 'অনলাইন ইউজার'),
          const SizedBox(width: 8),
          _stat(Icons.engineering, '$onlineTechs', 'অনলাইন টেকনিশিয়ান'),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          _stat(Icons.shopping_bag, '${app.orders}', 'অর্ডার'),
          const SizedBox(width: 8),
          _stat(Icons.event_available, '${app.bookings}', 'বুকিং'),
          const SizedBox(width: 8),
          _stat(Icons.dynamic_feed, '${app.posts.length}', 'ফিড পোস্ট'),
        ]),
        _head('নোটিফিকেশন / নোটিশ / ব্যানার পাঠান'),
        Wrap(spacing: 8, children: [
          for (final t in ['নোটিফিকেশন', 'নোটিশ', 'ব্যানার'])
            ChoiceChip(
              label: Text(t),
              selected: sendType == t,
              selectedColor: kPurple,
              onSelected: (_) => setState(() => sendType = t),
            ),
        ]),
        const SizedBox(height: 12),
        TextField(
            controller: titleC,
            decoration: const InputDecoration(
                labelText: 'শিরোনাম (Title)', prefixIcon: Icon(Icons.title))),
        const SizedBox(height: 12),
        TextField(
            controller: descC,
            maxLines: 3,
            decoration: const InputDecoration(
                labelText: 'বিবরণ (Description)',
                prefixIcon: Icon(Icons.description))),
        const SizedBox(height: 12),
        if (img != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.file(File(img!),
                height: 150, width: double.infinity, fit: BoxFit.cover),
          ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          icon: const Icon(Icons.photo_library),
          label: const Text('ব্যানার ছবি যোগ করুন'),
          onPressed: () async {
            final p = await pickPhoto(context);
            if (p != null) setState(() => img = p);
          },
        ),
        const SizedBox(height: 14),
        const Text('কোন কোন সেকশনে দেখাবে?',
            style: TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          for (final e in sectionNames.entries)
            FilterChip(
              label: Text(e.value),
              selected: app.bannerSections.contains(e.key),
              selectedColor: kPurple,
              onSelected: (v) => app.update(() => v
                  ? app.bannerSections.add(e.key)
                  : app.bannerSections.remove(e.key)),
            ),
        ]),
        const SizedBox(height: 14),
        FilledButton.icon(
          icon: const Icon(Icons.send),
          label: Text('$sendType পাঠান'),
          onPressed: _send,
        ),
        if (app.bannerOn)
          TextButton.icon(
            icon: const Icon(Icons.visibility_off),
            label: const Text('চালু ব্যানার বন্ধ করুন'),
            onPressed: () => app.update(() => app.bannerOn = false),
          ),
        if (app.notices.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final n in app.notices)
            Card(
                child: ListTile(
              leading: Icon(
                  n.$1 == 'ব্যানার'
                      ? Icons.campaign
                      : n.$1 == 'নোটিশ'
                          ? Icons.announcement
                          : Icons.notifications,
                  color: kCyan),
              title: Text('${n.$1}: ${n.$2}'),
              subtitle: Text(n.$3),
            )),
        ],
        _head('বিজ্ঞাপন কোন সেকশনে দেখাবে'),
        for (final e in sectionNames.entries)
          if (app.ads.containsKey(e.key))
            Card(
                child: SwitchListTile(
              secondary: Icon(Icons.campaign, color: kPink),
              title: Text('${e.value} বিজ্ঞাপন'),
              value: app.ads[e.key]!,
              onChanged: (v) => app.update(() => app.ads[e.key] = v),
            )),
        _head('অ্যাপ আইকন বদলান'),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (var i = 0; i < appIcons.length; i++)
            InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => app.update(() => app.appIconIdx = i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  gradient: LinearGradient(colors: [kPurple, kCyan]),
                  border: Border.all(
                      color: app.appIconIdx == i
                          ? Colors.white
                          : Colors.transparent,
                      width: 3),
                ),
                child: Icon(appIcons[i], size: 32, color: Colors.white),
              ),
            ),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              gradient: LinearGradient(colors: [kPurple, kCyan]),
              image: app.appIconImage != null
                  ? DecorationImage(
                      image: FileImage(File(app.appIconImage!)),
                      fit: BoxFit.cover)
                  : null,
            ),
            child: app.appIconImage == null
                ? Icon(appIcons[app.appIconIdx], size: 38, color: Colors.white)
                : null,
          ),
          const SizedBox(width: 14),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                const Text('নিজের আইকন ছবি আপলোড করুন',
                    style: TextStyle(fontWeight: FontWeight.w800)),
                Text('ছবি বাছলেই এখানে প্রিভিউ দেখাবে (ডেমো, এই ফোনে)।',
                    style: TextStyle(color: kMuted, fontSize: 12)),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.photo_library),
                  label: const Text('আইকন ছবি বাছুন'),
                  onPressed: () async {
                    final p = await pickPhoto(context);
                    if (p != null) app.update(() => app.appIconImage = p);
                  },
                ),
                if (app.appIconImage != null)
                  TextButton.icon(
                    icon: const Icon(Icons.delete, size: 16),
                    label: const Text('ছবি মুছুন'),
                    onPressed: () => app.update(() => app.appIconImage = null),
                  ),
              ])),
        ]),
        const SizedBox(height: 8),
        Text(
            'নোট: অ্যাপের ভেতরের আইকন/ছবি সাথে সাথে বদলায়। ফোনের হোম স্ক্রিনের (লঞ্চার) আইকন প্রোডাকশনে বদলাতে activity-alias সেটআপ বা নতুন APK/আপডেট লাগবে, আর সার্ভার কনফিগ দিয়ে কোন আইকন চালু থাকবে তা নিয়ন্ত্রণ করা যাবে — সার্ভার থেকে সরাসরি নতুন ছবি লঞ্চারে বসানো যায় না।',
            style: TextStyle(color: kMuted, fontSize: 12)),
        _head('থিম বদলান (লাইভ)'),
        for (var i = 0; i < palettes.length; i++)
          Card(
              child: ListTile(
            leading: Row(mainAxisSize: MainAxisSize.min, children: [
              for (final c in [
                palettes[i].bg,
                palettes[i].accent,
                palettes[i].accent2
              ])
                Container(
                  width: 20,
                  height: 20,
                  margin: const EdgeInsets.only(right: 4),
                  decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white24)),
                ),
            ]),
            title: Text(palettes[i].name),
            trailing: app.themeIdx == i
                ? Icon(Icons.check_circle, color: kCyan)
                : null,
            onTap: () => app.update(() => app.themeIdx = i),
          )),
        _head('অ্যাপের লেখা বদলান (সার্ভার-ড্রিভেন কনসেপ্ট)'),
        for (final e in app.texts.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextFormField(
              initialValue: e.value,
              decoration: InputDecoration(
                  labelText: e.key, prefixIcon: const Icon(Icons.text_fields)),
              onFieldSubmitted: (v) => app.update(() => app.texts[e.key] = v),
            ),
          ),
        Text(
            'লেখা বদলে Enter চাপলেই অ্যাপে লাইভ বদলাবে (যেমন ড্যাশবোর্ডের স্বাগত লেখা)। সার্ভার যুক্ত হলে এই লেখাগুলো সার্ভার থেকে সবার ফোনে যাবে।',
            style: TextStyle(color: kMuted, fontSize: 12)),
        _head('সব ইউজার ও টেকনিশিয়ান'),
        TextField(
          controller: searchC,
          onChanged: (v) => setState(() => query = v),
          decoration: const InputDecoration(
              hintText: 'নাম / মোবাইল নম্বর / ID দিয়ে খুঁজুন',
              prefixIcon: Icon(Icons.search)),
        ),
        const SizedBox(height: 10),
        if (users.isEmpty)
          Text('কেউ পাওয়া যায়নি', style: TextStyle(color: kMuted)),
        for (final u in users)
          Card(
              child: ListTile(
            leading: Stack(children: [
              avatar(u.name),
              Positioned(
                right: 0,
                bottom: 0,
                child: Icon(Icons.circle,
                    size: 13,
                    color: u.online
                        ? const Color(0xFF22C55E)
                        : const Color(0xFF6B7280)),
              ),
            ]),
            title: Text('${u.name} (${u.id})',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(
                '${u.role} • ${u.area} • ${u.phone}\n${u.online ? 'অনলাইন' : 'অফলাইন'} • শেষ দেখা: ${u.lastSeen} • কাজ সম্পন্ন: ${u.jobs.where((j) => j.$3).length}/${u.jobs.length}',
                style: TextStyle(color: kMuted, fontSize: 12)),
            isThreeLine: true,
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => AdminUserPage(user: u))),
          )),
        _head('অর্ডার ও বুকিং কন্ট্রোল'),
        Card(
            child: ListTile(
          leading: Icon(Icons.shopping_bag, color: kCyan),
          title: Text('মোট অর্ডার: ${app.orders}'),
          subtitle: const Text('ডেমো অর্ডার তালিকা সার্ভার যুক্ত হলে আসল হবে'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: () => app.update(
                    () => app.orders = app.orders > 0 ? app.orders - 1 : 0)),
            IconButton(
                icon: const Icon(Icons.add_circle_outline),
                onPressed: () => app.update(() => app.orders++)),
          ]),
        )),
        Card(
            child: ListTile(
          leading: Icon(Icons.event_available, color: kCyan),
          title: Text('মোট বুকিং: ${app.bookings}'),
          subtitle: const Text('ডেমো বুকিং তালিকা সার্ভার যুক্ত হলে আসল হবে'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: () => app.update(() =>
                    app.bookings = app.bookings > 0 ? app.bookings - 1 : 0)),
            IconButton(
                icon: const Icon(Icons.add_circle_outline),
                onPressed: () => app.update(() => app.bookings++)),
          ]),
        )),
        _head('ডেভেলপার ক্রেডিট ও যোগাযোগ'),
        TextFormField(
          initialValue: app.devCredit,
          decoration: const InputDecoration(
              labelText: 'Developer credit', prefixIcon: Icon(Icons.code)),
          onFieldSubmitted: (v) => app.update(() => app.devCredit = v),
        ),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: app.whatsappLink,
          decoration: const InputDecoration(
              labelText: 'WhatsApp link', prefixIcon: Icon(Icons.chat)),
          onFieldSubmitted: (v) => app.update(() => app.whatsappLink = v),
        ),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: app.telegramLink,
          decoration: const InputDecoration(
              labelText: 'Telegram link', prefixIcon: Icon(Icons.send)),
          onFieldSubmitted: (v) => app.update(() => app.telegramLink = v),
        ),
        const SizedBox(height: 8),
        Text(
            'লেখা বদলে Enter চাপলেই সেভ হবে (ডেমো, এই ফোনে)। সার্ভার যুক্ত হলে সবার ফোনে যাবে।',
            style: TextStyle(color: kMuted, fontSize: 12)),
        const SizedBox(height: 12),
        const DeveloperCredit(),
        _head('ছবি ম্যানেজমেন্ট (Pictures)'),
        Card(
            child: ListTile(
          leading: app.bannerImage != null
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.file(File(app.bannerImage!),
                      width: 48, height: 48, fit: BoxFit.cover))
              : Icon(Icons.campaign, color: kPink),
          title: const Text('ব্যানার ছবি'),
          subtitle: Text(app.bannerImage != null
              ? 'ছবি সেট করা আছে'
              : 'কোনো ছবি নেই — উপরে ব্যানার অংশ থেকে যোগ করুন'),
          trailing: app.bannerImage != null
              ? IconButton(
                  icon: const Icon(Icons.delete, color: Color(0xFFF87171)),
                  onPressed: () => app.update(() => app.bannerImage = null))
              : null,
        )),
        Card(
            child: ListTile(
          leading: app.appIconImage != null
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.file(File(app.appIconImage!),
                      width: 48, height: 48, fit: BoxFit.cover))
              : Image.asset('assets/app_icon.png', width: 48, height: 48),
          title: const Text('অ্যাপ আইকন ছবি'),
          subtitle: Text(app.appIconImage != null
              ? 'কাস্টম ছবি সেট করা আছে'
              : 'ডিফল্ট আইকন (icon-1) চলছে'),
          trailing: app.appIconImage != null
              ? IconButton(
                  icon: const Icon(Icons.delete, color: Color(0xFFF87171)),
                  onPressed: () => app.update(() => app.appIconImage = null))
              : null,
        )),
        for (final p in app.posts.where((p) => p.imagePath != null))
          Card(
              child: ListTile(
            leading: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.file(File(p.imagePath!),
                    width: 48, height: 48, fit: BoxFit.cover)),
            title: Text('ফিড ছবি — ${p.author}'),
            subtitle:
                Text(p.caption, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                icon: Icon(
                    app.hiddenPosts.contains(p)
                        ? Icons.visibility
                        : Icons.visibility_off,
                    color: kCyan),
                onPressed: () => app.update(() => app.hiddenPosts.contains(p)
                    ? app.hiddenPosts.remove(p)
                    : app.hiddenPosts.add(p)),
              ),
              IconButton(
                icon: const Icon(Icons.delete, color: Color(0xFFF87171)),
                onPressed: () => app.update(() => p.imagePath = null),
              ),
            ]),
          )),
        if (app.posts.every((p) => p.imagePath == null))
          Text(
              'ফিডে এখনো ছবিসহ পোস্ট নেই — ফিড থেকে ছবি পোস্ট করলে এখানে আসবে।',
              style: TextStyle(color: kMuted, fontSize: 12)),
        _head('অ্যাপের নাম বদলান'),
        TextFormField(
          initialValue: app.appName,
          decoration: const InputDecoration(
              labelText: 'App name (in-app)', prefixIcon: Icon(Icons.apps)),
          onFieldSubmitted: (v) => app.update(() => app.appName = v),
        ),
        const SizedBox(height: 8),
        Text(
            'নোট: অ্যাপের ভেতরের নাম সাথে সাথে বদলায়। হোম স্ক্রিনের নাম বদলাতে নতুন APK লাগবে।',
            style: TextStyle(color: kMuted, fontSize: 12)),
        _head('লঞ্চার আইকন — ৩০টি স্টাইল'),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 6, mainAxisSpacing: 8, crossAxisSpacing: 8),
          itemCount: 30,
          itemBuilder: (_, i) => InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setIconVariant(context, i + 1),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                    color:
                        app.iconVariant == i + 1 ? kCyan : Colors.transparent,
                    width: 3),
              ),
              clipBehavior: Clip.antiAlias,
              child: Image.asset(
                  'assets/icons/v${(i + 1).toString().padLeft(2, '0')}.png',
                  fit: BoxFit.cover),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
            'আইকনে চাপ দিলে অ্যাপের ভেতরের লোগো ও ফোনের হোম স্ক্রিনের (লঞ্চার) আইকন বদলাবে (activity-alias)। হোম স্ক্রিনে বদল দেখতে কয়েক সেকেন্ড লাগতে পারে।',
            style: TextStyle(color: kMuted, fontSize: 12)),
        _head('Force Update (CART3R-স্টাইল)'),
        TextFormField(
          initialValue: app.latestVersion,
          decoration: const InputDecoration(
              labelText: 'Latest version (যেমন 1.1.0)',
              prefixIcon: Icon(Icons.new_releases)),
          onFieldSubmitted: (v) => app.update(() => app.latestVersion = v),
        ),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: '${app.latestCode}',
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
              labelText: 'Latest version code (বর্তমান 1)',
              prefixIcon: Icon(Icons.pin)),
          onFieldSubmitted: (v) =>
              app.update(() => app.latestCode = int.tryParse(v) ?? 1),
        ),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: app.updateUrl,
          decoration: const InputDecoration(
              labelText: 'APK download URL', prefixIcon: Icon(Icons.link)),
          onFieldSubmitted: (v) => app.update(() => app.updateUrl = v),
        ),
        Card(
            child: SwitchListTile(
          secondary: Icon(Icons.lock, color: kPink),
          title: const Text('Force update (বাধ্যতামূলক)'),
          subtitle:
              const Text('চালু থাকলে আপডেট ছাড়া অ্যাপ ব্যবহার করা যাবে না'),
          value: app.forceUpdate,
          onChanged: (v) => app.update(() => app.forceUpdate = v),
        )),
        OutlinedButton.icon(
          icon: const Icon(Icons.preview),
          label: const Text('আপডেট স্ক্রিন প্রিভিউ দেখুন'),
          onPressed: () => Navigator.push(
              context, MaterialPageRoute(builder: (_) => const UpdatePage())),
        ),
        const SizedBox(height: 8),
        Text(
            'ডেমো: Latest code 1-এর বেশি বসালে Settings → আপডেট চেক-এ আপডেট স্ক্রিন আসবে। সার্ভার যুক্ত হলে এই কনফিগ সার্ভার থেকে সবার ফোনে যাবে।',
            style: TextStyle(color: kMuted, fontSize: 12)),
        _head('লাইভ ব্রডকাস্ট ও গ্রুপ কল'),
        TextFormField(
          initialValue: app.liveTitle,
          decoration: const InputDecoration(
              labelText: 'লাইভের শিরোনাম', prefixIcon: Icon(Icons.live_tv)),
          onFieldSubmitted: (v) => app.update(() => app.liveTitle = v),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
              child: FilledButton.icon(
            style: FilledButton.styleFrom(
                backgroundColor: app.liveOn
                    ? const Color(0xFF6B7280)
                    : const Color(0xFFDC2626)),
            icon: Icon(app.liveOn ? Icons.stop_circle : Icons.sensors),
            label: Text(app.liveOn ? 'লাইভ বন্ধ করুন' : 'সবার জন্য লাইভ শুরু'),
            onPressed: () {
              app.update(() => app.liveOn = !app.liveOn);
              if (app.liveOn) playSound('notification');
              snack(
                  context,
                  app.liveOn
                      ? 'লাইভ শুরু হয়েছে (ডেমো — সার্ভার/LiveKit যুক্ত হলে সব ইউজার নোটিফিকেশন পাবেন)'
                      : 'লাইভ বন্ধ হয়েছে');
            },
          )),
          const SizedBox(width: 10),
          Expanded(
              child: OutlinedButton.icon(
            icon: const Icon(Icons.groups),
            label: const Text('সবাইকে গ্রুপ কল'),
            onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const IncomingCallPage(
                        caller: 'Admin — গ্রুপ কল', group: true))),
          )),
        ]),
        if (app.liveOn)
          Card(
              child: ListTile(
            leading: const _LiveDot(),
            title: Text('LIVE: ${app.liveTitle}'),
            subtitle: const Text('ডেমো দর্শক: ১২৮ জন'),
            trailing: FilledButton(
              onPressed: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => const LivePage())),
              child: const Text('লাইভ দেখুন'),
            ),
          )),
        _head('কমিশন ও পেআউট'),
        TextFormField(
          initialValue: '${app.commissionPct}',
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
              labelText: 'কমিশন % (Admin-set)',
              prefixIcon: Icon(Icons.percent)),
          onFieldSubmitted: (v) =>
              app.update(() => app.commissionPct = int.tryParse(v) ?? 10),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < app.payouts.length; i++)
          Card(
              child: ListTile(
            leading: Icon(Icons.payments, color: kCyan),
            title: Text('${app.payouts[i].$1} — ৳${app.payouts[i].$2}'),
            subtitle: Text('${app.payouts[i].$3} • ${app.payouts[i].$4}'),
            trailing: app.payouts[i].$4 == 'অপেক্ষমাণ'
                ? FilledButton(
                    onPressed: () => app.update(() => app.payouts[i] = (
                          app.payouts[i].$1,
                          app.payouts[i].$2,
                          app.payouts[i].$3,
                          'সম্পন্ন'
                        )),
                    child: const Text('পে করুন'))
                : const Icon(Icons.check_circle, color: Color(0xFF22C55E)),
          )),
        Text('ডেমো পেআউট — সার্ভার/পেমেন্ট যুক্ত হলে আসল টাকা যাবে।',
            style: TextStyle(color: kMuted, fontSize: 12)),
        _head('মালিকের দোকান প্রোমো (Owner Shop Promo)'),
        Card(
            child: SwitchListTile(
          secondary: Icon(Icons.storefront, color: kPink),
          title: const Text('প্রোমো ব্যানার চালু/বন্ধ'),
          subtitle: const Text('ড্যাশবোর্ড ও প্রোফাইলে সব ইউজার দেখবেন'),
          value: app.ownerPromoOn,
          onChanged: (v) => app.update(() => app.ownerPromoOn = v),
        )),
        TextFormField(
          initialValue: app.ownerPromoTitle,
          decoration: const InputDecoration(
              labelText: 'দোকানের নাম', prefixIcon: Icon(Icons.store)),
          onFieldSubmitted: (v) => app.update(() => app.ownerPromoTitle = v),
        ),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: app.ownerPromoDesc,
          maxLines: 2,
          decoration: const InputDecoration(
              labelText: 'প্রোমো বিবরণ', prefixIcon: Icon(Icons.description)),
          onFieldSubmitted: (v) => app.update(() => app.ownerPromoDesc = v),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          icon: const Icon(Icons.photo_library),
          label: const Text('দোকানের ছবি বদলান'),
          onPressed: () async {
            final p = await pickPhoto(context);
            if (p != null) app.update(() => app.ownerPromoImage = p);
          },
        ),
        const SizedBox(height: 12),
        const OwnerPromo(),
        _head('ফিড মডারেশন'),
        for (final p in List.of(app.posts))
          Card(
              child: ListTile(
            leading: avatar(p.author),
            title: Text(p.author,
                style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(p.caption,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: kMuted, fontSize: 12)),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                icon: Icon(
                    app.hiddenPosts.contains(p)
                        ? Icons.visibility
                        : Icons.visibility_off,
                    color: kCyan),
                tooltip: app.hiddenPosts.contains(p) ? 'দেখান' : 'লুকান',
                onPressed: () => app.update(() => app.hiddenPosts.contains(p)
                    ? app.hiddenPosts.remove(p)
                    : app.hiddenPosts.add(p)),
              ),
              IconButton(
                icon: const Icon(Icons.delete, color: Color(0xFFF87171)),
                tooltip: 'ডিলিট',
                onPressed: () => app.update(() => app.posts.remove(p)),
              ),
            ]),
          )),
        const SizedBox(height: 30),
      ]),
    );
  }
}

class AdminUserPage extends StatelessWidget {
  final DemoUser user;
  const AdminUserPage({super.key, required this.user});
  @override
  Widget build(BuildContext context) {
    final done = user.jobs.where((j) => j.$3).length;
    return Scaffold(
      appBar: AppBar(title: Text(user.name)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Center(
            child: Stack(children: [
          avatar(user.name, r: 44),
          Positioned(
            right: 2,
            bottom: 2,
            child: Icon(Icons.circle,
                size: 20,
                color: user.online
                    ? const Color(0xFF22C55E)
                    : const Color(0xFF6B7280)),
          ),
        ])),
        const SizedBox(height: 12),
        Center(
            child: Text(user.name,
                style: const TextStyle(
                    fontSize: 22, fontWeight: FontWeight.w900))),
        Center(
            child: Text('${user.role} • ID: ${user.id} • ${user.area}',
                style: TextStyle(color: kMuted))),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(
              child: FilledButton.icon(
            icon: const Icon(Icons.chat_bubble),
            label: const Text('মেসেজ করুন'),
            onPressed: () {
              Chat? chat;
              for (final c in app.chats) {
                if (c.name == user.name) chat = c;
              }
              chat ??=
                  Chat(user.name, user.role, '', 'এখন', online: user.online);
              if (!app.chats.contains(chat)) {
                app.update(() => app.chats.insert(0, chat!));
              }
              Navigator.push(context,
                  MaterialPageRoute(builder: (_) => ChatPage(chat: chat!)));
            },
          )),
          const SizedBox(width: 10),
          Expanded(
              child: OutlinedButton.icon(
            icon: const Icon(Icons.call),
            label: const Text('কল করুন'),
            onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => CallPage(name: user.name, video: false))),
          )),
          const SizedBox(width: 10),
          Expanded(
              child: OutlinedButton.icon(
            icon: const Icon(Icons.videocam),
            label: const Text('ভিডিও'),
            onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => CallPage(name: user.name, video: true))),
          )),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
              child: FilledButton.icon(
            style: FilledButton.styleFrom(
                backgroundColor: app.bannedUsers.contains(user.id)
                    ? const Color(0xFF16A34A)
                    : const Color(0xFFDC2626)),
            icon: Icon(app.bannedUsers.contains(user.id)
                ? Icons.lock_open
                : Icons.block),
            label: Text(app.bannedUsers.contains(user.id)
                ? 'আনব্যান করুন'
                : 'ব্যান করুন'),
            onPressed: () => app.update(() => app.bannedUsers.contains(user.id)
                ? app.bannedUsers.remove(user.id)
                : app.bannedUsers.add(user.id)),
          )),
          const SizedBox(width: 10),
          Expanded(
              child: OutlinedButton.icon(
            icon: const Icon(Icons.delete_forever, color: Color(0xFFF87171)),
            label: const Text('ইউজার ডিলিট'),
            onPressed: () {
              app.update(() => app.deletedUsers.add(user.id));
              Navigator.pop(context);
              snack(context, '${user.name} ডিলিট হয়েছে (ডেমো)');
            },
          )),
        ]),
        const SizedBox(height: 16),
        Card(
            child: Column(children: [
          _row(Icons.badge, 'ইউজার ID', user.id),
          _row(Icons.phone, 'মোবাইল', user.phone),
          _row(Icons.work, 'ধরন', user.role),
          _row(Icons.location_on, 'এলাকা', user.area),
          _row(Icons.circle, 'অবস্থা', user.online ? 'অনলাইন' : 'অফলাইন'),
          _row(Icons.schedule, 'শেষ দেখা (Last seen)', user.lastSeen),
          _row(Icons.task_alt, 'কাজ সম্পন্ন', '$doneটি'),
          _row(Icons.pending_actions, 'কাজ বাকি',
              '${user.jobs.length - done}টি'),
        ])),
        const SizedBox(height: 18),
        const Text('কাজের তালিকা (কার জন্য করেছেন)',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        if (user.jobs.isEmpty)
          Text('এখনো কোনো কাজ নেই', style: TextStyle(color: kMuted)),
        for (final j in user.jobs)
          Card(
              child: ListTile(
            leading: Icon(j.$3 ? Icons.check_circle : Icons.pending,
                color:
                    j.$3 ? const Color(0xFF22C55E) : const Color(0xFFFBBF24)),
            title: Text(j.$1),
            subtitle: Text('কাস্টমার/অপর পক্ষ: ${j.$2}',
                style: TextStyle(color: kMuted)),
            trailing: Chip(
              label: Text(j.$3 ? 'সম্পন্ন' : 'বাকি'),
              backgroundColor:
                  j.$3 ? const Color(0xFF123524) : const Color(0xFF3A2A10),
            ),
          )),
        const SizedBox(height: 18),
        const Text('অনলাইন / অফলাইন হিস্টরি',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        for (final h in user.history)
          Card(
              child: ListTile(
            leading: Icon(h.$1 ? Icons.login : Icons.logout,
                color:
                    h.$1 ? const Color(0xFF22C55E) : const Color(0xFF9CA3AF)),
            title: Text(h.$2),
            subtitle: Text(h.$1 ? 'অনলাইন হয়েছেন' : 'অফলাইন হয়েছেন',
                style: TextStyle(color: kMuted, fontSize: 12)),
          )),
        const SizedBox(height: 10),
        Text(
            'ডেমো হিস্টরি — সার্ভার যুক্ত হলে আসল অনলাইন/অফলাইন সময় এখানে জমা হবে।',
            style: TextStyle(color: kMuted, fontSize: 12)),
        const SizedBox(height: 30),
      ]),
    );
  }

  Widget _row(IconData icon, String k, String v) => ListTile(
        dense: true,
        leading: Icon(icon, color: kCyan, size: 20),
        title: Text(k, style: TextStyle(color: kMuted, fontSize: 13)),
        trailing: Text(v, style: const TextStyle(fontWeight: FontWeight.w700)),
      );
}

class DeveloperCredit extends StatelessWidget {
  const DeveloperCredit({super.key});
  Future<void> _open(BuildContext c, String url) async {
    final ok =
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)
            .catchError((_) => false);
    if (!ok && c.mounted) {
      showDialog(
        context: c,
        builder: (_) => AlertDialog(
          backgroundColor: kSurface,
          title: const Text('যোগাযোগ লিংক'),
          content: Text(
              '$url\n\n(প্লেসহোল্ডার লিংক — Admin Panel থেকে আসল লিংক বসান)'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('ঠিক আছে')),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      color: const Color(0xFF1B1440),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          Icon(Icons.code, color: kCyan),
          const SizedBox(height: 8),
          Text('Developed by', style: TextStyle(color: kMuted, fontSize: 12)),
          const SizedBox(height: 4),
          Text(app.devCredit,
              textAlign: TextAlign.center,
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
                child: FilledButton.icon(
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF25D366)),
              icon: const Icon(Icons.chat),
              label: const Text('WhatsApp'),
              onPressed: () => _open(context, app.whatsappLink),
            )),
            const SizedBox(width: 10),
            Expanded(
                child: FilledButton.icon(
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF229ED9)),
              icon: const Icon(Icons.send),
              label: const Text('Telegram'),
              onPressed: () => _open(context, app.telegramLink),
            )),
          ]),
        ]),
      ),
    );
  }
}

class SplashGate extends StatefulWidget {
  const SplashGate({super.key});
  @override
  State<SplashGate> createState() => _SplashGateState();
}

/// Entrance is decorative and never blocks: it runs ~0.8s while the
/// cached session/settings restore in parallel, can be tapped/skipped
/// instantly, and if the cache is somehow slower than the entrance a
/// skeleton shimmer (never a spinner) shows until it is ready — with a
/// 2s timeout so the app always opens.
class _SplashGateState extends State<SplashGate>
    with SingleTickerProviderStateMixin {
  bool _entranceDone = false;
  bool _skipped = false;
  late final c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 750))
    ..forward();
  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 850), () {
      if (mounted) setState(() => _entranceDone = true);
    });
    app.loadCache().timeout(const Duration(seconds: 2), onTimeout: () {
      app.cacheReady = true;
    }).then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ready = app.cacheReady;
    if ((_entranceDone || _skipped) && ready) {
      return app.loggedIn ? const Shell() : const AuthScreen();
    }
    if ((_entranceDone || _skipped) && !ready) {
      return const Scaffold(body: SafeArea(child: SkeletonList()));
    }
    return Scaffold(
      body: GestureDetector(
        onTap: () => setState(() => _skipped = true),
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            gradient: LinearGradient(
                colors: [kBg, kPurple.withOpacity(.55), kBg],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter),
          ),
          child: SafeArea(
            child: Column(children: [
              Align(
                alignment: Alignment.topRight,
                child: TextButton(
                  onPressed: () => setState(() => _skipped = true),
                  child: Text(app.t('স্কিপ করুন →', 'Skip →'),
                      style: const TextStyle(color: Colors.white70)),
                ),
              ),
              const Spacer(),
              ScaleTransition(
                scale: CurvedAnimation(parent: c, curve: Curves.easeOutBack),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(36),
                    boxShadow: [
                      BoxShadow(color: kPurple.withOpacity(.6), blurRadius: 40)
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(36),
                    child: Image.asset(app.logoAsset,
                        width: 150,
                        height: 150,
                        fit: BoxFit.cover,
                        cacheWidth: 450),
                  ),
                ),
              ),
              const SizedBox(height: 26),
              FadeTransition(
                opacity: c,
                child: Text(app.appName,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 28, fontWeight: FontWeight.w900)),
              ),
              const SizedBox(height: 8),
              FadeTransition(
                opacity: c,
                child: Text(app.texts['tagline'] ?? '',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: kMuted)),
              ),
              const SizedBox(height: 34),
              // Shimmer bar instead of a progress spinner.
              const SizedBox(width: 200, child: Shimmer(height: 6, radius: 8)),
              const Spacer(),
              Text(app.devCredit,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: kMuted, fontSize: 12)),
              const SizedBox(height: 22),
            ]),
          ),
        ),
      ),
    );
  }
}

// ---------------- Sounds / Update / Live / Calls / Wallet ----------------
final _player = AudioPlayer();
Future<void> playSound(String kind) async {
  final on = kind == 'ringtone'
      ? app.soundRingtone
      : kind == 'message'
          ? app.soundMessage
          : app.soundNotification;
  if (!on) return;
  try {
    await _player.stop();
    await _player.play(AssetSource('sounds/$kind.wav'));
  } catch (_) {}
}

Future<void> setIconVariant(BuildContext c, int i) async {
  app.update(() {
    app.iconVariant = i;
    app.logoAsset = 'assets/icons/v${i.toString().padLeft(2, '0')}.png';
  });
  try {
    await const MethodChannel('techseba/icon')
        .invokeMethod('setIcon', {'index': i});
    if (c.mounted) {
      snack(c,
          'আইকন $i সেট হয়েছে — হোম স্ক্রিনে দেখুন (কয়েক সেকেন্ড লাগতে পারে)');
    }
  } catch (_) {
    if (c.mounted) snack(c, 'অ্যাপের ভেতরের লোগো বদলেছে (ডেমো)');
  }
}

const currentVersion = '1.0.0';
const currentCode = 1;

void checkUpdate(BuildContext c, {bool manual = false}) {
  if (app.latestCode > currentCode) {
    Navigator.push(c, MaterialPageRoute(builder: (_) => const UpdatePage()));
  } else if (manual) {
    snack(
        c,
        app.t('আপনার অ্যাপ আপ-টু-ডেট আছে (v$currentVersion)',
            'Your app is up to date (v$currentVersion)'));
  }
}

class UpdatePage extends StatelessWidget {
  const UpdatePage({super.key});
  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !app.forceUpdate,
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(children: [
              const Spacer(),
              ClipRRect(
                borderRadius: BorderRadius.circular(32),
                child: Image.asset(app.logoAsset,
                    width: 120, height: 120, fit: BoxFit.cover),
              ),
              const SizedBox(height: 24),
              Text(app.t('নতুন আপডেট এসেছে!', 'New update available!'),
                  style: const TextStyle(
                      fontSize: 26, fontWeight: FontWeight.w900)),
              const SizedBox(height: 10),
              Text(
                  app.t(
                      'বর্তমান: v$currentVersion ($currentCode)\nনতুন: v${app.latestVersion} (${app.latestCode})',
                      'Current: v$currentVersion ($currentCode)\nNew: v${app.latestVersion} (${app.latestCode})'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: kMuted)),
              if (app.forceUpdate) ...[
                const SizedBox(height: 12),
                Text(
                    app.t('এই আপডেট বাধ্যতামূলক — আপডেট ছাড়া অ্যাপ চলবে না।',
                        'This update is mandatory.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFFF87171))),
              ],
              const SizedBox(height: 28),
              FilledButton.icon(
                icon: const Icon(Icons.download),
                label: Text(app.t('এখনই আপডেট করুন', 'Update now')),
                onPressed: () async {
                  final ok = await launchUrl(Uri.parse(app.updateUrl),
                          mode: LaunchMode.externalApplication)
                      .catchError((_) => false);
                  if (!ok && context.mounted) {
                    snack(context, 'ডাউনলোড লিংক: ${app.updateUrl}');
                  }
                },
              ),
              if (!app.forceUpdate)
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(app.t('পরে করব', 'Later')),
                ),
              const Spacer(),
            ]),
          ),
        ),
      ),
    );
  }
}

class LiveBanner extends StatelessWidget {
  const LiveBanner({super.key});
  @override
  Widget build(BuildContext context) {
    if (!app.liveOn) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => const LivePage())),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: const LinearGradient(
                colors: [Color(0xFFDC2626), Color(0xFF7C3AED)]),
          ),
          child: Row(children: [
            const _LiveDot(),
            const SizedBox(width: 10),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text('LIVE: ${app.liveTitle}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w900, color: Colors.white)),
                  const Text('ডেমো দর্শক: ১২৮ জন • দেখতে চাপ দিন',
                      style: TextStyle(color: Colors.white70, fontSize: 12)),
                ])),
            const Icon(Icons.play_circle_fill, color: Colors.white, size: 34),
          ]),
        ),
      ),
    );
  }
}

class LivePage extends StatefulWidget {
  const LivePage({super.key});
  @override
  State<LivePage> createState() => _LivePageState();
}

class _LivePageState extends State<LivePage> {
  final comments = <String>[
    'সুমাইয়া: খুব উপকারী লাইভ!',
    'তানভীর: এসির গ্যাস নিয়ে প্রশ্ন আছে'
  ];
  final c = TextEditingController();
  int hearts = 342;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('LIVE: ${app.liveTitle}')),
      body: Column(children: [
        Container(
          height: 300,
          width: double.infinity,
          decoration: BoxDecoration(
            gradient: LinearGradient(colors: [kPurple, kCyan, kPink]),
          ),
          child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            _LiveDot(),
            SizedBox(height: 12),
            Icon(Icons.live_tv, size: 80, color: Colors.white),
            SizedBox(height: 10),
            Text('লাইভ ভিডিও (ডেমো স্ক্রিন)',
                style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                    color: Colors.white)),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                  'সত্যিকারের লাইভ এখনো যুক্ত নয় — LiveKit/সার্ভার সেটআপ হলে এখানেই লাইভ হবে।',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70, fontSize: 12)),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Icon(Icons.visibility, color: kMuted, size: 18),
            const Text(' ১২৮ দর্শক (ডেমো)'),
            const Spacer(),
            IconButton(
              icon: const Icon(Icons.favorite, color: Color(0xFFF43F5E)),
              onPressed: () => setState(() => hearts++),
            ),
            Text('$hearts'),
          ]),
        ),
        Expanded(
            child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            for (final cm in comments)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(cm),
              ),
          ],
        )),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
          child: Row(children: [
            Expanded(
                child: TextField(
              controller: c,
              decoration: const InputDecoration(hintText: 'কমেন্ট লিখুন...'),
            )),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () {
                if (c.text.trim().isEmpty) return;
                playSound('message');
                setState(() => comments.add('${app.name}: ${c.text.trim()}'));
                c.clear();
              },
              child: const Icon(Icons.send),
            ),
          ]),
        ),
      ]),
    );
  }
}

class IncomingCallPage extends StatefulWidget {
  final String caller;
  final bool group;
  const IncomingCallPage({super.key, required this.caller, this.group = false});
  @override
  State<IncomingCallPage> createState() => _IncomingCallPageState();
}

class _IncomingCallPageState extends State<IncomingCallPage> {
  bool ringing = true;
  @override
  void initState() {
    super.initState();
    _ring();
  }

  Future<void> _ring() async {
    while (ringing && mounted) {
      await playSound('ringtone');
      await Future.delayed(const Duration(seconds: 3));
    }
  }

  @override
  void dispose() {
    ringing = false;
    _player.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
              colors: [kBg, kPurple.withOpacity(.6), kBg],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter),
        ),
        child: SafeArea(
          child: Column(children: [
            const SizedBox(height: 70),
            Text(widget.group ? 'গ্রুপ কল আসছে...' : 'কল আসছে...',
                style: TextStyle(color: kMuted)),
            const SizedBox(height: 20),
            TweenAnimationBuilder<double>(
              tween: Tween(begin: .85, end: 1.05),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeInOut,
              builder: (_, v, child) => Transform.scale(scale: v, child: child),
              child: avatar(widget.caller, r: 56),
            ),
            const SizedBox(height: 20),
            Text(widget.caller,
                style:
                    const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            Text('Home Appliance Fix BD • ডেমো কল',
                style: TextStyle(color: kMuted, fontSize: 12)),
            const Spacer(),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              Column(children: [
                InkWell(
                  borderRadius: BorderRadius.circular(50),
                  onTap: () {
                    ringing = false;
                    _player.stop();
                    Navigator.pop(context);
                    snack(context, 'কল বাতিল করা হয়েছে');
                  },
                  child: Container(
                    width: 76,
                    height: 76,
                    decoration: const BoxDecoration(
                        color: Color(0xFFDC2626), shape: BoxShape.circle),
                    child: const Icon(Icons.call_end,
                        size: 34, color: Colors.white),
                  ),
                ),
                const SizedBox(height: 8),
                const Text('বাতিল'),
              ]),
              Column(children: [
                InkWell(
                  borderRadius: BorderRadius.circular(50),
                  onTap: () {
                    ringing = false;
                    _player.stop();
                    Navigator.pushReplacement(
                        context,
                        MaterialPageRoute(
                            builder: (_) => widget.group
                                ? const GroupCallPage()
                                : CallPage(name: widget.caller, video: true)));
                  },
                  child: Container(
                    width: 76,
                    height: 76,
                    decoration: const BoxDecoration(
                        color: Color(0xFF16A34A), shape: BoxShape.circle),
                    child:
                        const Icon(Icons.call, size: 34, color: Colors.white),
                  ),
                ),
                const SizedBox(height: 8),
                const Text('রিসিভ করুন'),
              ]),
            ]),
            const SizedBox(height: 60),
          ]),
        ),
      ),
    );
  }
}

class GroupCallPage extends StatelessWidget {
  const GroupCallPage({super.key});
  @override
  Widget build(BuildContext context) {
    final people = [
      'Admin',
      'রফিকুল ইসলাম',
      'কামাল হোসেন',
      'সুমাইয়া আক্তার',
      'তানভীর আহমেদ',
      'আরিফুল হক'
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('গ্রুপ কল (লাইভ UI ডেমো)')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Text(
              'সত্যিকারের গ্রুপ কল এখনো যুক্ত নয় — LiveKit/সার্ভার সেটআপ হলে এই স্ক্রিনেই সবাই কথা বলতে পারবেন।',
              style: TextStyle(color: kMuted, fontSize: 12)),
        ),
        Expanded(
            child: GridView.builder(
          padding: const EdgeInsets.all(14),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2, mainAxisSpacing: 12, crossAxisSpacing: 12),
          itemCount: people.length,
          itemBuilder: (_, i) => Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              gradient: LinearGradient(colors: [
                [kPurple, kCyan, kPink][i % 3],
                kSurface,
              ]),
            ),
            child:
                Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              avatar(people[i], r: 34),
              const SizedBox(height: 10),
              Text(people[i],
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const _LiveDot(),
                const SizedBox(width: 6),
                Text(i == 0 ? 'হোস্ট' : 'যুক্ত আছেন',
                    style: const TextStyle(fontSize: 11)),
              ]),
            ]),
          ),
        )),
        Padding(
          padding: const EdgeInsets.only(bottom: 34),
          child:
              Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            _btn(Icons.mic_off, kCard, () => snack(context, 'ডেমো বাটন')),
            _btn(Icons.call_end, const Color(0xFFDC2626),
                () => Navigator.pop(context),
                big: true),
            _btn(Icons.videocam_off, kCard, () => snack(context, 'ডেমো বাটন')),
          ]),
        ),
      ]),
    );
  }

  Widget _btn(IconData icon, Color bg, VoidCallback onTap,
          {bool big = false}) =>
      InkWell(
        borderRadius: BorderRadius.circular(50),
        onTap: onTap,
        child: Container(
          width: big ? 76 : 60,
          height: big ? 76 : 60,
          decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
          child: Icon(icon, size: big ? 34 : 26, color: Colors.white),
        ),
      );
}

class WalletPage extends StatelessWidget {
  const WalletPage({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(app.t('ওয়ালেট ও লেজার', 'Wallet & Ledger'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: LinearGradient(colors: [kPurple, kCyan]),
          ),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('ওয়ালেট ব্যালেন্স',
                style: TextStyle(color: Colors.white70)),
            Text('৳${app.walletBalance}',
                style: const TextStyle(
                    fontSize: 36,
                    fontWeight: FontWeight.w900,
                    color: Colors.white)),
            Text('কমিশন: ${app.commissionPct}% (Admin-set)',
                style: const TextStyle(color: Colors.white70)),
          ]),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          icon: const Icon(Icons.payments),
          label: const Text('পেআউট রিকোয়েস্ট করুন'),
          onPressed: () {
            app.update(() => app.payouts.insert(
                0, (app.name, app.walletBalance, 'bKash', 'অপেক্ষমাণ')));
            snack(context,
                'পেআউট রিকোয়েস্ট পাঠানো হয়েছে (ডেমো — Admin পে করলে টাকা যাবে)');
          },
        ),
        const SizedBox(height: 20),
        const Text('লেজার (আয়-ব্যয়ের হিসাব)',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: app.ledger.length,
          itemBuilder: (context, li) {
            final l = app.ledger[li];
            return Card(
                child: ListTile(
              leading: Icon(
                  l.$2 >= 0 ? Icons.arrow_downward : Icons.arrow_upward,
                  color: l.$2 >= 0
                      ? const Color(0xFF22C55E)
                      : const Color(0xFFF87171)),
              title: Text(l.$1),
              subtitle: Text(l.$3, style: TextStyle(color: kMuted)),
              trailing: Text('${l.$2 >= 0 ? '+' : ''}৳${l.$2}',
                  style: TextStyle(
                      fontWeight: FontWeight.w900,
                      color: l.$2 >= 0
                          ? const Color(0xFF22C55E)
                          : const Color(0xFFF87171))),
            ));
          },
        ),
        const SizedBox(height: 18),
        const Text('পেআউট রেকর্ড',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: app.payouts.length,
          itemBuilder: (context, i) {
            final p = app.payouts[i];
            return Card(
                child: ListTile(
              leading: Icon(Icons.payments, color: kCyan),
              title: Text('${p.$1} — ৳${p.$2}'),
              subtitle: Text('${p.$3} • ${p.$4}'),
            ));
          },
        ),
        const SizedBox(height: 10),
        Text('ডেমো ওয়ালেট — সার্ভার/পেমেন্ট যুক্ত হলে আসল হিসাব হবে।',
            style: TextStyle(color: kMuted, fontSize: 12)),
      ]),
    );
  }
}

class OwnerPromo extends StatelessWidget {
  const OwnerPromo({super.key});
  @override
  Widget build(BuildContext context) {
    if (!app.ownerPromoOn) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: FadeSlide(
        child: Card(
          clipBehavior: Clip.antiAlias,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Stack(children: [
              app.ownerPromoImage != null
                  ? Image.file(File(app.ownerPromoImage!),
                      height: 190,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      cacheWidth: 900,
                      frameBuilder: shimmerFrame)
                  : Image.asset('assets/owner_shop.png',
                      height: 190,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      cacheWidth: 900,
                      frameBuilder: shimmerFrame),
              Positioned(
                left: 12,
                top: 12,
                child: Chip(
                  avatar: Icon(Icons.verified, size: 16, color: kCyan),
                  label: const Text('মালিকের দোকান • Owner Shop'),
                  backgroundColor: Colors.black54,
                ),
              ),
            ]),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(app.ownerPromoTitle,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 6),
                    Text(app.ownerPromoDesc, style: TextStyle(color: kMuted)),
                    const SizedBox(height: 14),
                    Row(children: [
                      Expanded(
                          child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF25D366)),
                        icon: const Icon(Icons.chat),
                        label: const Text('WhatsApp'),
                        onPressed: () async {
                          final ok = await launchUrl(
                                  Uri.parse(app.whatsappLink),
                                  mode: LaunchMode.externalApplication)
                              .catchError((_) => false);
                          if (!ok && context.mounted) {
                            snack(context, 'WhatsApp: ${app.whatsappLink}');
                          }
                        },
                      )),
                      const SizedBox(width: 10),
                      Expanded(
                          child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF229ED9)),
                        icon: const Icon(Icons.send),
                        label: const Text('Telegram'),
                        onPressed: () async {
                          final ok = await launchUrl(
                                  Uri.parse(app.telegramLink),
                                  mode: LaunchMode.externalApplication)
                              .catchError((_) => false);
                          if (!ok && context.mounted) {
                            snack(context, 'Telegram: ${app.telegramLink}');
                          }
                        },
                      )),
                    ]),
                  ]),
            ),
          ]),
        ),
      ),
    );
  }
}
