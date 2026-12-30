/// A club's time zone and currency.
library;

import 'open_club.dart';
import 'widgets/common.dart' show db;

/// The currencies to pick from: code, name, and what is written in front
/// of an amount. The database has the same list (currency_symbol).
const currencies = [
  (code: 'PHP', name: 'Philippine peso', symbol: '₱'),
  (code: 'SGD', name: 'Singapore dollar', symbol: r'S$'),
  (code: 'MYR', name: 'Malaysian ringgit', symbol: 'RM'),
  (code: 'IDR', name: 'Indonesian rupiah', symbol: 'Rp'),
  (code: 'THB', name: 'Thai baht', symbol: '฿'),
  (code: 'VND', name: 'Vietnamese dong', symbol: '₫'),
  (code: 'HKD', name: 'Hong Kong dollar', symbol: r'HK$'),
  (code: 'TWD', name: 'New Taiwan dollar', symbol: r'NT$'),
  (code: 'CNY', name: 'Chinese yuan', symbol: 'CN¥'),
  (code: 'JPY', name: 'Japanese yen', symbol: '¥'),
  (code: 'KRW', name: 'South Korean won', symbol: '₩'),
  (code: 'INR', name: 'Indian rupee', symbol: '₹'),
  (code: 'AED', name: 'UAE dirham', symbol: 'AED '),
  (code: 'AUD', name: 'Australian dollar', symbol: r'A$'),
  (code: 'NZD', name: 'New Zealand dollar', symbol: r'NZ$'),
  (code: 'USD', name: 'US dollar', symbol: r'$'),
  (code: 'CAD', name: 'Canadian dollar', symbol: r'CA$'),
  (code: 'GBP', name: 'British pound', symbol: '£'),
  (code: 'EUR', name: 'Euro', symbol: '€'),
];

/// What is written in front of an amount in [currency].
String currencySymbol(String currency) => currencies
    .firstWhere((c) => c.code == currency, orElse: () => currencies.first)
    .symbol;

/// The time zones to pick from, by the name the database knows them by.
const timeZones = {
  'Asia/Manila': 'Philippines',
  'Asia/Singapore': 'Singapore',
  'Asia/Kuala_Lumpur': 'Malaysia',
  'Asia/Brunei': 'Brunei',
  'Asia/Jakarta': 'Indonesia (Jakarta)',
  'Asia/Makassar': 'Indonesia (Bali)',
  'Asia/Jayapura': 'Indonesia (Papua)',
  'Asia/Bangkok': 'Thailand',
  'Asia/Ho_Chi_Minh': 'Vietnam',
  'Asia/Phnom_Penh': 'Cambodia',
  'Asia/Vientiane': 'Laos',
  'Asia/Yangon': 'Myanmar',
  'Asia/Hong_Kong': 'Hong Kong',
  'Asia/Taipei': 'Taiwan',
  'Asia/Shanghai': 'China',
  'Asia/Tokyo': 'Japan',
  'Asia/Seoul': 'South Korea',
  'Asia/Kolkata': 'India',
  'Asia/Dubai': 'United Arab Emirates',
  'Asia/Qatar': 'Qatar',
  'Asia/Riyadh': 'Saudi Arabia',
  'Pacific/Guam': 'Guam',
  'Australia/Perth': 'Australia (Perth)',
  'Australia/Brisbane': 'Australia (Brisbane)',
  'Australia/Adelaide': 'Australia (Adelaide)',
  'Australia/Sydney': 'Australia (Sydney)',
  'Pacific/Auckland': 'New Zealand',
  'Europe/London': 'United Kingdom',
  'Europe/Paris': 'Central Europe',
  'Pacific/Honolulu': 'USA (Hawaii)',
  'America/Los_Angeles': 'USA and Canada (Pacific)',
  'America/Denver': 'USA and Canada (Mountain)',
  'America/Chicago': 'USA and Canada (Central)',
  'America/New_York': 'USA and Canada (Eastern)',
};

class ClubBasics {
  const ClubBasics({this.timeZone = 'Asia/Manila', this.currency = 'PHP'});

  factory ClubBasics.fromRow(Map<String, dynamic> row) => ClubBasics(
    timeZone: row['timezone'] as String? ?? 'Asia/Manila',
    // Not there until club_time_zone_and_currency.sql is run.
    currency: row['currency'] as String? ?? 'PHP',
  );

  final String timeZone;
  final String currency;

  static final setting = ClubSetting(
    'clubs',
    key: 'id',
    standard: const ClubBasics(),
    fromRow: ClubBasics.fromRow,
  );

  /// The basics of the club on screen.
  static ClubBasics get shown => setting.shown;

  /// Saves a club's choice (head coach only).
  static Future<void> save(String clubId, ClubBasics basics) async {
    await db.rpc(
      'set_club_basics',
      params: {
        'p_club_id': clubId,
        'p_timezone': basics.timeZone,
        'p_currency': basics.currency,
      },
    );
    setting.saved(clubId, basics);
  }
}
