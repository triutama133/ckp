import 'package:flutter/material.dart';

import 'package:catatan_keuangan_pintar/services/locale_service.dart';

/// One built-in category: a stable [key], the name stored on transactions
/// ([stored], English and language-neutral), bilingual display names, an icon,
/// a colour and the words that make the chat parser pick it.
///
/// Transactions keep the plain category NAME as text, so the catalog never
/// renames anything that is already stored. Old names ("Bensin", "Eating Out",
/// "Gaji & Tunjangan"…) are listed in [aliases] so they still resolve to the
/// right icon, translated label and keywords.
class CategoryDef {
  final String key;
  final String type; // income | expense | saving | investment
  final String stored;
  final String idName;
  final IconData icon;
  final Color color;
  final List<String> keywords;
  final List<String> aliases;

  /// Which of [aliases] are English (all other aliases are Indonesian). Needed
  /// so a name is only translated when it is in the *other* language.
  final List<String> enAliases;

  const CategoryDef({
    required this.key,
    required this.type,
    required this.stored,
    required this.idName,
    required this.icon,
    required this.color,
    required this.keywords,
    this.aliases = const [],
    this.enAliases = const [],
  });

  String get label => tr(idName, stored);
}

class CategoryCatalog {
  CategoryCatalog._();

  static const _orange = Color(0xFFEF6C00);
  static const _green = Color(0xFF2E7D32);
  static const _blue = Color(0xFF1E88E5);
  static const _teal = Color(0xFF00897B);
  static const _purple = Color(0xFF8E24AA);
  static const _pink = Color(0xFFD81B60);
  static const _red = Color(0xFFE53935);
  static const _indigo = Color(0xFF3949AB);
  static const _amber = Color(0xFFF9A825);
  static const _brown = Color(0xFF6D4C41);
  static const _grey = Color(0xFF607D8B);

  static const List<CategoryDef> all = [
    // ───────────── Expenses ─────────────
    CategoryDef(
      key: 'food',
      type: 'expense',
      stored: 'Food & Drinks',
      idName: 'Makan & Minum',
      icon: Icons.restaurant_rounded,
      color: _orange,
      keywords: [
        'makan',
        'mkn',
        'minum',
        'nongkrong',
        'ngopi',
        'hangout',
        'sarapan',
        'lunch',
        'dinner',
        'breakfast',
        'coffee',
        'kopi',
        'cafe',
        'kafe',
        'restoran',
        'resto',
        'restaurant',
        'warteg',
        'warung makan',
        'jajan',
        'snack',
        'gofood',
        'grabfood',
        'shopeefood',
        'bakso',
        'nasi',
        'ayam',
        'mie',
        'boba',
        'eating out',
        'makan diluar',
        'makan di luar',
        'food',
        'drink',
        'kuliner',
        'gorengan',
        'es teh',
        'burger',
        'pizza',
        'sushi',
        'brunch',
        'snacks',
        'takeout',
        'takeaway',
        'delivery',
        'beer',
        'tea',
        'bubble tea',
        'meal',
        'meals',
        'nasgor',
        'soto',
        'sate',
        'roti',
        'martabak',
        'es kopi',
        'kopi susu',
        'mcd',
        'kfc',
        'starbucks',
      ],
      aliases: [
        'Eating Out',
        'Jajan',
        'Makanan',
        'Makan',
        'Minuman',
        'Makanan & Minuman',
        'Food',
        'Food & Beverage',
      ],
      enAliases: ['Eating Out', 'Food', 'Food & Beverage'],
    ),
    CategoryDef(
      key: 'groceries',
      type: 'expense',
      stored: 'Groceries',
      idName: 'Belanja Dapur',
      icon: Icons.shopping_basket_rounded,
      color: _green,
      keywords: [
        'groceries',
        'belanja',
        'belanja bulanan',
        'belanja dapur',
        'sayur',
        'sayuran',
        'ikan',
        'beras',
        'buah',
        'daging',
        'telur',
        'minyak goreng',
        'bahan masak',
        'bahan memasak',
        'bahan masakan',
        'galon',
        'sembako',
        'supermarket',
        'pasar',
        'indomaret',
        'alfamart',
        'alfamidi',
        'tempe',
        'tahu',
        'gula',
        'susu',
        'grocery',
        'vegetables',
        'fruit',
        'fruits',
        'market',
        'costco',
        'walmart',
        'tesco',
        'aldi',
        'trader joes',
        'sayur mayur',
        'minyak',
        'sabun cuci',
        'deterjen',
      ],
      aliases: [
        'Belanja',
        'Beras',
        'Buah',
        'Bahan Memasak',
        'Galon',
        'Supermarket',
      ],
      enAliases: ['Supermarket'],
    ),
    CategoryDef(
      key: 'transport',
      type: 'expense',
      stored: 'Transport',
      idName: 'Transportasi',
      icon: Icons.directions_bus_rounded,
      color: _blue,
      keywords: [
        'transport',
        'transportasi',
        'ojek',
        'ojol',
        'grab',
        'gojek',
        'taksi',
        'taxi',
        'bus',
        'busway',
        'kereta',
        'krl',
        'mrt',
        'lrt',
        'tol',
        'parkir',
        'angkot',
        'bluebird',
        'tiket kereta',
        'ongkos',
        'uber',
        'lyft',
        'cab',
        'metro',
        'subway',
        'train',
        'ride',
        'toll',
        'parking',
        'commute',
        'e-toll',
        'etoll',
        'tiket bus',
        'travel kota',
      ],
      aliases: ['Transport', 'Transportasi'],
      enAliases: ['Transport'],
    ),
    CategoryDef(
      key: 'fuel',
      type: 'expense',
      stored: 'Fuel',
      idName: 'Bensin',
      icon: Icons.local_gas_station_rounded,
      color: _red,
      keywords: [
        'bensin',
        'bbm',
        'pertamax',
        'pertalite',
        'solar',
        'fuel',
        'pertamina',
        'shell',
        'isi bensin',
        'isi bbm',
        'petrol',
        'gasoline',
        'gas station',
        'pertamax turbo',
        'dexlite',
        'isi tangki',
      ],
      aliases: ['Bensin', 'BBM'],
    ),
    CategoryDef(
      key: 'bills',
      type: 'expense',
      stored: 'Bills',
      idName: 'Tagihan',
      icon: Icons.receipt_long_rounded,
      color: _amber,
      keywords: [
        'tagihan',
        'bills',
        'bill',
        'listrik',
        'pln',
        'token listrik',
        'pdam',
        'air',
        'air bersih',
        'sampah',
        'elpiji',
        'gas',
        'ipl',
        'iuran',
        'internet',
        'wifi',
        'indihome',
        'langganan',
        'electricity',
        'water',
        'utilities',
        'utilitas',
        'electric',
        'water bill',
        'phone bill',
        'internet bill',
        'subscription',
        'pajak bumi',
        'pbb',
        'listrik prabayar',
      ],
      aliases: [
        'Listrik',
        'PDAM (AIR)',
        'Gas',
        'Sampah',
        'Tagihan',
        'Utilitas',
        'Utilities',
      ],
      enAliases: ['Utilities'],
    ),
    CategoryDef(
      key: 'phone',
      type: 'expense',
      stored: 'Phone & Data',
      idName: 'Pulsa & Data',
      icon: Icons.phone_android_rounded,
      color: _indigo,
      keywords: [
        'pulsa',
        'paket data',
        'kuota',
        'data',
        'telkomsel',
        'xl',
        'indosat',
        'by.u',
        'smartfren',
        'tri',
        'top up pulsa',
        'isi pulsa',
        'phone',
        'mobile data',
        'data plan',
        'pulsa listrik',
      ],
      aliases: ['Pulsa', 'Paket Data', 'Internet & Pulsa'],
    ),
    CategoryDef(
      key: 'housing',
      type: 'expense',
      stored: 'Rent & Home',
      idName: 'Sewa & Rumah',
      icon: Icons.home_rounded,
      color: _brown,
      keywords: [
        'sewa',
        'kontrakan',
        'bayar kontrakan',
        'kost',
        'kos',
        'rent',
        'kpr',
        'mortgage',
        'perbaikan rumah',
        'perbaikan',
        'renovasi',
        'perabot',
        'furniture',
        'laundry',
        'tukang',
        'cat rumah',
        'home repair',
        'landlord',
        'plumber',
        'kontrak rumah',
        'biaya kos',
      ],
      aliases: ['Kontrakan', 'Perbaikan Rumah', 'Rent', 'Rumah Tangga'],
      enAliases: ['Rent'],
    ),
    CategoryDef(
      key: 'health',
      type: 'expense',
      stored: 'Health',
      idName: 'Kesehatan',
      icon: Icons.medical_services_rounded,
      color: _red,
      keywords: [
        'dokter',
        'obat',
        'apotek',
        'apotik',
        'farmasi',
        'rumah sakit',
        'rs',
        'klinik',
        'berobat',
        'pengobatan',
        'cek dokter',
        'vitamin',
        'lab',
        'dokter gigi',
        'kimia farma',
        'guardian',
        'watsons',
        'health',
        'medicine',
        'doctor',
        'pharmacy',
        'dentist',
        'hospital',
        'therapy',
        'gym',
        'fitness',
        'checkup',
        'cek kesehatan',
        'medical',
      ],
      aliases: ['Berobat/Pengobatan', 'Kesehatan'],
    ),
    CategoryDef(
      key: 'education',
      type: 'expense',
      stored: 'Education',
      idName: 'Pendidikan',
      icon: Icons.school_rounded,
      color: _indigo,
      keywords: [
        'sekolah',
        'biaya sekolah',
        'uang sekolah',
        'spp',
        'kuliah',
        'uang kuliah',
        'kursus',
        'les',
        'buku',
        'seragam',
        'tuition',
        'school',
        'course',
        'pendidikan',
        'wisuda',
        'books',
        'textbook',
        'class',
        'kelas',
        'ujian',
        'tuition fee',
        'buku pelajaran',
      ],
      aliases: ['Biaya Sekolah', 'Uang Kuliah', 'Pendidikan'],
    ),
    CategoryDef(
      key: 'shopping',
      type: 'expense',
      stored: 'Shopping',
      idName: 'Belanja Barang',
      icon: Icons.shopping_bag_rounded,
      color: _pink,
      keywords: [
        'shopping',
        'tokopedia',
        'shopee',
        'lazada',
        'blibli',
        'bukalapak',
        'tiktok shop',
        'baju',
        'pakaian',
        'sepatu',
        'tas',
        'fashion',
        'elektronik',
        'gadget',
        'belanja online',
        'jaket',
        'celana',
        'shoes',
        'clothes',
        'clothing',
        'shirt',
        'jacket',
        'amazon',
        'ebay',
        'mall',
        'headphones',
        'electronics',
        'kemeja',
        'kaos',
        'laptop',
        'komputer',
        'handphone',
        'smartphone',
        'iphone',
        'televisi',
        'kulkas',
        'mesin cuci',
        'keyboard',
        'headset',
        'earphone',
        'charger',
        'powerbank',
        'kamera',
        'jam tangan',
        'kacamata',
        'sandal',
        'hoodie',
        'sweater',
        'dress',
        'topi',
        'hp',
        'tv',
      ],
      aliases: ['Belanja Online', 'Pakaian'],
    ),
    CategoryDef(
      key: 'entertainment',
      type: 'expense',
      stored: 'Entertainment',
      idName: 'Hiburan',
      icon: Icons.movie_rounded,
      color: _purple,
      keywords: [
        'hiburan',
        'nonton',
        'bioskop',
        'film',
        'cgv',
        'xxi',
        'netflix',
        'spotify',
        'disney',
        'youtube premium',
        'streaming',
        'game',
        'konser',
        'rekreasi',
        'karaoke',
        'entertainment',
        'movie',
        'cinema',
        'hulu',
        'apple music',
        'steam',
        'playstation',
        'xbox',
        'bowling',
        'theme park',
        'dufan',
        'ancol',
      ],
      aliases: ['Hiburan', 'Rekreasi'],
    ),
    CategoryDef(
      key: 'travel',
      type: 'expense',
      stored: 'Travel',
      idName: 'Liburan',
      icon: Icons.flight_rounded,
      color: _teal,
      keywords: [
        'liburan',
        'travel',
        'traveling',
        'tiket pesawat',
        'pesawat',
        'hotel',
        'penginapan',
        'wisata',
        'tiket wisata',
        'vacation',
        'trip',
        'umroh',
        'umroh biaya',
        'airbnb',
        'traveloka',
        'tiket.com',
        'flight',
        'flights',
        'airline',
        'booking',
        'hostel',
        'tour',
        'ticket to',
        'kereta jarak jauh',
        'tiket kapal',
      ],
      aliases: ['Umroh Biaya', 'Wisata'],
    ),
    CategoryDef(
      key: 'family',
      type: 'expense',
      stored: 'Kids & Family',
      idName: 'Anak & Keluarga',
      icon: Icons.child_care_rounded,
      color: _pink,
      keywords: [
        'pampers',
        'popok',
        'susu formula',
        'mainan',
        'anak',
        'bayi',
        'daycare',
        'uang saku',
        'baby',
        'kids',
        'toys',
        'diapers',
        'nanny',
        'babysitter',
        'pengasuh',
        'stroller',
        'school supplies kids',
        'kasih adik',
        'kasih kakak',
        'kasih ibu',
        'kasih bapak',
        'kasih ayah',
        'kasih anak',
        'kasih istri',
        'kasih suami',
        'to my sister',
        'to my brother',
        'ke ibu',
        'ke bapak',
        'ke ayah',
        'ke orang tua',
        'ke ortu',
        'orang tua',
        'ortu',
        'mertua',
        'uang bulanan',
        'nafkah',
        'to mom',
        'to dad',
        'to my parents',
        'for my parents',
      ],
      aliases: ['Pampers', 'Anak'],
    ),
    CategoryDef(
      key: 'giving',
      type: 'expense',
      stored: 'Gifts & Giving',
      idName: 'Donasi & Hadiah',
      icon: Icons.volunteer_activism_rounded,
      color: _pink,
      keywords: [
        'traktir',
        'zakat',
        'infaq',
        'infak',
        'sedekah',
        'donasi',
        'hadiah',
        'gift',
        'kado',
        'sumbangan',
        'amal',
        'kondangan',
        'angpao',
        'sumbang',
        'charity',
        'donation',
        'present',
        'tip',
        'tips',
        'offering',
        'persembahan',
        'tithe',
        'sumbangan masjid',
        'kotak amal',
        'arisan',
      ],
      aliases: ['Zakat', 'Infaq', 'Gift', 'Hadiah'],
      enAliases: ['Gift'],
    ),
    CategoryDef(
      key: 'debt',
      type: 'expense',
      stored: 'Installments & Debt',
      idName: 'Cicilan & Hutang',
      icon: Icons.credit_score_rounded,
      color: _red,
      keywords: [
        'cicilan',
        'cicil',
        'kredit',
        'hutang',
        'utang',
        'pinjaman',
        'paylater',
        'kartu kredit',
        'angsuran',
        'bayar hutang',
        'installment',
        'loan',
        'debt',
        'kredivo',
        'akulaku',
        'credit card payment',
        'bayar kartu kredit',
        'mortgage payment',
        'repay',
        'repayment',
        'bayar pinjol',
        'pinjol',
      ],
      aliases: ['Cicilan'],
    ),
    CategoryDef(
      key: 'vehicle',
      type: 'expense',
      stored: 'Vehicle Care',
      idName: 'Perawatan Kendaraan',
      icon: Icons.car_repair_rounded,
      color: _blue,
      keywords: [
        'servis',
        'service motor',
        'servis motor',
        'servis mobil',
        'bengkel',
        'ganti oli',
        'oli',
        'ban',
        'tambal ban',
        'stnk',
        'pajak kendaraan',
        'pajak motor',
        'pajak mobil',
        'cuci mobil',
        'cuci motor',
        'car wash',
        'car repair',
        'tune up',
        'sparepart',
        'aki',
        'mechanic',
        'oil change',
      ],
    ),
    CategoryDef(
      key: 'insurance',
      type: 'expense',
      stored: 'Insurance',
      idName: 'Asuransi',
      icon: Icons.shield_rounded,
      color: _teal,
      keywords: [
        'asuransi',
        'premi',
        'bpjs',
        'insurance',
        'prudential',
        'allianz',
      ],
    ),
    CategoryDef(
      key: 'personal',
      type: 'expense',
      stored: 'Personal Care',
      idName: 'Perawatan Diri',
      icon: Icons.spa_rounded,
      color: _pink,
      keywords: [
        'salon',
        'potong rambut',
        'barbershop',
        'barber',
        'cukur',
        'skincare',
        'kosmetik',
        'spa',
        'make up',
        'makeup',
        'perawatan',
        'haircut',
        'nails',
        'manicure',
        'massage',
        'pijat',
        'creambath',
        'parfum',
      ],
    ),
    CategoryDef(
      key: 'pets',
      type: 'expense',
      stored: 'Pets',
      idName: 'Hewan Peliharaan',
      icon: Icons.pets_rounded,
      color: _brown,
      keywords: [
        'kucing',
        'anjing',
        'pakan',
        'makanan kucing',
        'pasir kucing',
        'dokter hewan',
        'vet',
        'pet',
        'pets',
      ],
    ),
    CategoryDef(
      key: 'other_expense',
      type: 'expense',
      stored: 'Other',
      idName: 'Lain-lain',
      icon: Icons.more_horiz_rounded,
      color: _grey,
      keywords: ['lain-lain', 'lain lain', 'lainnya', 'other', 'misc'],
      aliases: ['Lain-lain', 'Lainnya', 'Others'],
      enAliases: ['Others'],
    ),

    // ───────────── Income ─────────────
    CategoryDef(
      key: 'salary',
      type: 'income',
      stored: 'Salary',
      idName: 'Gaji',
      icon: Icons.payments_rounded,
      color: _green,
      keywords: [
        'gaji',
        'salary',
        'upah',
        'tunjangan',
        'tunjangan kinerja',
        'tunjangan keluarga',
        'uang makan',
        'honor',
        'payroll',
        'gajian',
        'wage',
        'paycheck',
        'got paid',
        'wages',
        'gaji pokok',
        'slip gaji',
      ],
      aliases: ['Gaji & Tunjangan', 'Gaji', 'Tunjangan'],
    ),
    CategoryDef(
      key: 'bonus',
      type: 'income',
      stored: 'Bonus',
      idName: 'Bonus & THR',
      icon: Icons.emoji_events_rounded,
      color: _amber,
      keywords: [
        'bonus',
        'thr',
        'insentif',
        'komisi',
        'uang bonus',
        'bonus anak',
        'commission',
        'incentive',
        'tip',
        'year end bonus',
        '13th',
        'tunjangan hari raya',
      ],
      aliases: ['Bonus Anak Sekolah', 'THR', 'Uang Bonus'],
    ),
    CategoryDef(
      key: 'business',
      type: 'income',
      stored: 'Business & Freelance',
      idName: 'Usaha & Freelance',
      icon: Icons.storefront_rounded,
      color: _teal,
      keywords: [
        'jualan',
        'usaha',
        'omzet',
        'freelance',
        'proyek',
        'laba',
        'penjualan',
        'dagang',
        'hasil jual',
        'business',
        'sales',
        'client',
        'klien',
        'orderan',
        'invoice',
        'invoiced',
        'revenue',
        'profit usaha',
        'pelanggan',
        'customer',
        'client payment',
      ],
    ),
    CategoryDef(
      key: 'rental_income',
      type: 'income',
      stored: 'Rental Income',
      idName: 'Sewa Diterima',
      icon: Icons.key_rounded,
      color: _brown,
      keywords: [
        'terima kontrakan',
        'sewa kontrakan',
        'kontrakan',
        'terima sewa',
        'sewa masuk',
        'kos masuk',
        'rental income',
      ],
      aliases: ['Kontrakan'],
    ),
    CategoryDef(
      key: 'gift_income',
      type: 'income',
      stored: 'Gifts Received',
      idName: 'Pemberian',
      icon: Icons.redeem_rounded,
      color: _pink,
      keywords: [
        'dikasih',
        'dapat uang dari',
        'dapat dari',
        'uang dari',
        'diberi',
        'angpao',
        'hadiah dari',
        'uang jajan',
        'warisan',
        'gift received',
        'transfer dari',
        'kiriman',
      ],
    ),
    CategoryDef(
      key: 'investment_return',
      type: 'income',
      stored: 'Investment Returns',
      idName: 'Hasil Investasi',
      icon: Icons.trending_up_rounded,
      color: _green,
      keywords: [
        'dividen',
        'bunga',
        'cuan',
        'profit',
        'imbal hasil',
        'kupon',
        'capital gain',
        'dividend',
        'interest',
        'return',
        'dividend payout',
        'bagi hasil',
        'return investasi',
      ],
    ),
    CategoryDef(
      key: 'other_income',
      type: 'income',
      stored: 'Other Income',
      idName: 'Pemasukan Lain',
      icon: Icons.add_card_rounded,
      color: _grey,
      keywords: [
        'pemasukan lain',
        'refund',
        'cashback',
        'terima uang',
        'other income',
        'pengembalian',
        'jual',
        'terjual',
        'sold',
        'sell',
        'resale',
        'dijual',
      ],
    ),

    // ───────────── Savings ─────────────
    CategoryDef(
      key: 'emergency',
      type: 'saving',
      stored: 'Emergency Fund',
      idName: 'Dana Darurat',
      icon: Icons.health_and_safety_rounded,
      color: _red,
      keywords: ['dana darurat', 'tabungan darurat', 'emergency'],
      aliases: ['Dana Darurat', 'Dana darurat'],
    ),
    CategoryDef(
      key: 'savings',
      type: 'saving',
      stored: 'Savings',
      idName: 'Tabungan',
      icon: Icons.savings_rounded,
      color: _green,
      keywords: [
        'tabungan',
        'nabung',
        'menabung',
        'saving',
        'savings',
        'simpan',
      ],
      aliases: ['Tabungan'],
    ),
    CategoryDef(
      key: 'pilgrimage',
      type: 'saving',
      stored: 'Hajj, Umrah & Qurban',
      idName: 'Haji, Umroh & Qurban',
      icon: Icons.mosque_rounded,
      color: _teal,
      keywords: [
        'haji',
        'biaya haji',
        'tabungan umroh',
        'umroh tabungan',
        'qurban',
        'kurban',
        'hajj',
        'umrah',
      ],
      aliases: ['Haji', 'Umroh', 'Qurban'],
    ),
    CategoryDef(
      key: 'vehicle_fund',
      type: 'saving',
      stored: 'Vehicle Fund',
      idName: 'Dana Kendaraan',
      icon: Icons.directions_car_rounded,
      color: _blue,
      keywords: ['mobil', 'motor', 'sepeda', 'kendaraan', 'car', 'bike'],
      aliases: ['Mobil', 'Motor', 'Sepeda'],
    ),
    CategoryDef(
      key: 'home_fund',
      type: 'saving',
      stored: 'Home Fund',
      idName: 'Dana Rumah',
      icon: Icons.house_rounded,
      color: _brown,
      keywords: ['rumah', 'dp rumah', 'beli rumah', 'tanah', 'home fund'],
      aliases: ['Rumah'],
    ),
    CategoryDef(
      key: 'education_fund',
      type: 'saving',
      stored: 'Education Fund',
      idName: 'Dana Pendidikan',
      icon: Icons.school_outlined,
      color: _indigo,
      keywords: [
        'uang kuliah tabungan',
        'dana pendidikan',
        'tabungan sekolah',
        'education fund',
      ],
      aliases: ['Uang Kuliah'],
    ),

    // ───────────── Investments ─────────────
    CategoryDef(
      key: 'stocks_funds',
      type: 'investment',
      stored: 'Stocks & Funds',
      idName: 'Saham & Reksadana',
      icon: Icons.candlestick_chart_rounded,
      color: _indigo,
      keywords: [
        'saham',
        'reksadana',
        'obligasi',
        'sbn',
        'etf',
        'beli saham',
        'beli reksadana',
        'beli obligasi',
        'kripto',
        'crypto',
        'bitcoin',
        'stock',
        'stocks',
        'mutual fund',
        'bond',
      ],
      aliases: ['Investasi'],
    ),
    CategoryDef(
      key: 'deposit',
      type: 'investment',
      stored: 'Deposits',
      idName: 'Deposito',
      icon: Icons.account_balance_rounded,
      color: _teal,
      keywords: ['deposito', 'time deposit', 'deposit berjangka'],
    ),
  ];

  static final Map<String, CategoryDef> _byKey = {
    for (final d in all) d.key: d,
  };

  /// name (lower-case) → defs claiming it, in catalog order.
  static final Map<String, List<CategoryDef>> _byName = _buildNameIndex();

  static Map<String, List<CategoryDef>> _buildNameIndex() {
    final m = <String, List<CategoryDef>>{};
    void add(String n, CategoryDef d) {
      final list = m.putIfAbsent(n.trim().toLowerCase(), () => []);
      if (!list.contains(d)) list.add(d);
    }

    for (final d in all) {
      add(d.stored, d);
      add(d.idName, d);
      for (final a in d.aliases) {
        add(a, d);
      }
    }
    return m;
  }

  static CategoryDef? byKey(String key) => _byKey[key];

  /// Finds the built-in definition for a stored category name (any language,
  /// current or legacy). When several definitions claim the name ("Kontrakan"
  /// is both rent paid and rent received) the one matching [type] wins.
  /// Custom categories return null.
  static CategoryDef? defFor(String? name, {String? type}) {
    if (name == null) return null;
    final hits = _byName[name.trim().toLowerCase()];
    if (hits == null || hits.isEmpty) return null;
    if (type != null) {
      for (final d in hits) {
        if (d.type == type) return d;
      }
    }
    return hits.first;
  }

  /// Name to show the user. Built-ins are translated only when they are in the
  /// OTHER language: "Groceries" becomes "Belanja Dapur" in Indonesian, and
  /// "Bensin" becomes "Fuel" in English, but a name the user (or an older
  /// version) wrote in the current language stays exactly as it is. Custom
  /// categories are never touched.
  static String displayName(String? name, {String? type}) {
    if (name == null || name.trim().isEmpty) return '';
    final d = defFor(name, type: type);
    if (d == null) return name;
    final low = name.trim().toLowerCase();
    final isEn =
        low == d.stored.toLowerCase() ||
        d.enAliases.any((a) => a.toLowerCase() == low);
    if (LocaleService.instance.isIndonesian) {
      return isEn ? d.idName : name;
    }
    return isEn ? (low == d.stored.toLowerCase() ? name : d.stored) : d.stored;
  }

  /// Icon for any category name; falls back to a type icon, then a generic one.
  static IconData iconFor(String? name, {String? type}) {
    final d = defFor(name, type: type);
    if (d != null) return d.icon;
    switch (type) {
      case 'income':
        return Icons.arrow_downward_rounded;
      case 'saving':
        return Icons.savings_rounded;
      case 'investment':
        return Icons.show_chart_rounded;
      default:
        return Icons.label_rounded;
    }
  }

  static Color colorFor(String? name, {String? type}) {
    final d = defFor(name, type: type);
    if (d != null) return d.color;
    switch (type) {
      case 'income':
        return _green;
      case 'saving':
        return _teal;
      case 'investment':
        return _indigo;
      default:
        return _grey;
    }
  }

  /// The name a new transaction should be stored under. If the user already
  /// has a category that means the same thing (e.g. "Bensin" for Fuel) keep
  /// using it so budgets and history stay in one bucket; otherwise the
  /// definition's own stored name.
  static String canonicalName(
    String name, {
    String? type,
    Iterable<String> existing = const [],
  }) {
    final d = defFor(name, type: type);
    if (d == null) return name;
    for (final e in existing) {
      if (e == name) return e;
    }
    final lowered = d.stored.toLowerCase();
    for (final e in existing) {
      if (e.toLowerCase() == lowered) return e;
    }
    for (final e in existing) {
      if (defFor(e, type: d.type)?.key == d.key) return e;
    }
    return d.stored;
  }

  /// Whether [kw] appears in already lower-cased [text]. Short or single
  /// words must match whole words ("air" must not fire inside "cair",
  /// "rs" not inside "kursi"); longer words may be prefixes ("makanan").
  static bool keywordHit(String text, String kw) {
    if (kw.isEmpty) return false;
    if (kw.contains(' ') || kw.contains('.') || kw.contains('-')) {
      return text.contains(kw);
    }
    final tokens = text.split(RegExp(r'[^a-z0-9]+'));
    if (kw.length <= 4) return tokens.contains(kw);
    return tokens.any((t) => t == kw || t.startsWith(kw));
  }

  static List<CategoryDef> forType(String type) =>
      all.where((d) => d.type == type).toList();
}
