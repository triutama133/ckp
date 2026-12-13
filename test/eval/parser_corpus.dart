/// Real-world phrases and what the chat parser must make of them.
///
/// To add one: append a line, run `flutter test test/eval`. A failing phrase
/// is either a parser bug (fix the parser) or a wrong expectation (fix here).
/// Group the lines by what they exercise, so a regression is easy to place.
library;

class EvalCase {
  final String text;
  final String intent;

  /// For `create`: the amounts in order (a list of items gives several).
  final List<num>? amounts;

  /// For `create`: 'expense', 'income', 'saving', 'investment'.
  final String? type;

  /// For `create`: the category of the first item (stored English name).
  final String? category;

  /// For other intents: key -> value that must match in the result.
  final Map<String, Object?> fields;

  const EvalCase(
    this.text,
    this.intent, {
    this.amounts,
    this.type,
    this.category,
    this.fields = const {},
  });
}

const Map<String, List<EvalCase>> parserCorpus = {
  // ---------------------------------------------------------------------
  'expenses, Indonesian': [
    EvalCase(
      'makan siang 25rb',
      'create',
      amounts: [25000],
      type: 'expense',
      category: 'Food & Drinks',
    ),
    EvalCase(
      'kopi 18k',
      'create',
      amounts: [18000],
      type: 'expense',
      category: 'Food & Drinks',
    ),
    EvalCase(
      'bensin 50rb',
      'create',
      amounts: [50000],
      type: 'expense',
      category: 'Fuel',
    ),
    EvalCase(
      'parkir 3000',
      'create',
      amounts: [3000],
      type: 'expense',
      category: 'Transport',
    ),
    EvalCase(
      'ojol 23.500',
      'create',
      amounts: [23500],
      type: 'expense',
      category: 'Transport',
    ),
    EvalCase(
      'grab ke kantor 45rb',
      'create',
      amounts: [45000],
      type: 'expense',
      category: 'Transport',
    ),
    EvalCase(
      'beli pulsa 100rb',
      'create',
      amounts: [100000],
      type: 'expense',
      category: 'Phone & Data',
    ),
    EvalCase(
      'bayar listrik 350rb',
      'create',
      amounts: [350000],
      type: 'expense',
      category: 'Bills',
    ),
    EvalCase(
      'bayar wifi 400rb',
      'create',
      amounts: [400000],
      type: 'expense',
      category: 'Bills',
    ),
    EvalCase(
      'netflix 54rb',
      'create',
      amounts: [54000],
      type: 'expense',
      category: 'Entertainment',
    ),
    EvalCase(
      'nonton bioskop 100rb',
      'create',
      amounts: [100000],
      type: 'expense',
      category: 'Entertainment',
    ),
    EvalCase(
      'belanja bulanan 1,2jt',
      'create',
      amounts: [1200000],
      type: 'expense',
      category: 'Groceries',
    ),
    EvalCase(
      'beli sepatu 450.000',
      'create',
      amounts: [450000],
      type: 'expense',
      category: 'Shopping',
    ),
    EvalCase(
      'sedekah 20rb',
      'create',
      amounts: [20000],
      type: 'expense',
      category: 'Gifts & Giving',
    ),
    EvalCase(
      'servis motor 250rb',
      'create',
      amounts: [250000],
      type: 'expense',
      category: 'Vehicle Care',
    ),
    EvalCase(
      'potong rambut 50rb',
      'create',
      amounts: [50000],
      type: 'expense',
      category: 'Personal Care',
    ),
    EvalCase(
      'jajan 7500',
      'create',
      amounts: [7500],
      type: 'expense',
      category: 'Food & Drinks',
    ),
    EvalCase(
      'es teh 5rb',
      'create',
      amounts: [5000],
      type: 'expense',
      category: 'Food & Drinks',
    ),
    EvalCase(
      'gofood 67rb',
      'create',
      amounts: [67000],
      type: 'expense',
      category: 'Food & Drinks',
    ),
    EvalCase(
      'shopeefood 41rb',
      'create',
      amounts: [41000],
      type: 'expense',
      category: 'Food & Drinks',
    ),
    EvalCase(
      'makan di shopeefood 41rb',
      'create',
      amounts: [41000],
      type: 'expense',
      category: 'Food & Drinks',
    ),
    EvalCase(
      'beli baju di shopee 100rb',
      'create',
      amounts: [100000],
      type: 'expense',
      category: 'Shopping',
    ),
    EvalCase(
      'bayar kos 1,5 juta',
      'create',
      amounts: [1500000],
      type: 'expense',
      category: 'Rent & Home',
    ),
    EvalCase(
      'spp anak 750rb',
      'create',
      amounts: [750000],
      type: 'expense',
      category: 'Kids & Family',
    ),
    EvalCase(
      'obat batuk 35rb',
      'create',
      amounts: [35000],
      type: 'expense',
      category: 'Health',
    ),
    EvalCase(
      'dokter 150rb',
      'create',
      amounts: [150000],
      type: 'expense',
      category: 'Health',
    ),
    EvalCase(
      'tol 18rb',
      'create',
      amounts: [18000],
      type: 'expense',
      category: 'Transport',
    ),
    EvalCase(
      'makan 2 ribu',
      'create',
      amounts: [2000],
      type: 'expense',
      category: 'Food & Drinks',
    ),
    EvalCase('beli galon 20 rb', 'create', amounts: [20000], type: 'expense'),
    EvalCase(
      'ikan 25rb',
      'create',
      amounts: [25000],
      type: 'expense',
      category: 'Groceries',
    ),
    EvalCase(
      'top up ovo 50rb',
      'create',
      amounts: [50000],
      type: 'expense',
      category: 'E-Wallet',
    ),
    EvalCase(
      'topup gopay 100rb',
      'create',
      amounts: [100000],
      type: 'expense',
      category: 'E-Wallet',
    ),
    EvalCase(
      'top up pulsa 50rb',
      'create',
      amounts: [50000],
      type: 'expense',
      category: 'Phone & Data',
    ),
    EvalCase(
      'top up 50rb',
      'create',
      amounts: [50000],
      type: 'expense',
      category: 'Phone & Data',
    ),
  ],
  // ---------------------------------------------------------------------
  'income': [
    EvalCase(
      'gaji 8jt',
      'create',
      amounts: [8000000],
      type: 'income',
      category: 'Salary',
    ),
    EvalCase(
      'dapat gaji 7.500.000',
      'create',
      amounts: [7500000],
      type: 'income',
      category: 'Salary',
    ),
    EvalCase(
      'terima bonus 2jt',
      'create',
      amounts: [2000000],
      type: 'income',
      category: 'Bonus',
    ),
    EvalCase(
      'untung jualan 150rb',
      'create',
      amounts: [150000],
      type: 'income',
      category: 'Business & Freelance',
    ),
    EvalCase(
      'freelance masuk 1,5jt',
      'create',
      amounts: [1500000],
      type: 'income',
      category: 'Business & Freelance',
    ),
    EvalCase(
      'cashback 12rb',
      'create',
      amounts: [12000],
      type: 'income',
      category: 'Other Income',
    ),
    EvalCase(
      'thr 1jt',
      'create',
      amounts: [1000000],
      type: 'income',
      category: 'Bonus',
    ),
    EvalCase(
      'dividen 80rb',
      'create',
      amounts: [80000],
      type: 'income',
      category: 'Investment Returns',
    ),
    EvalCase(
      'dapet transferan dari ibu 500rb',
      'create',
      amounts: [500000],
      type: 'income',
    ),
    EvalCase('dikasih ayah 200rb', 'create', amounts: [200000], type: 'income'),
  ],
  // ---------------------------------------------------------------------
  'English': [
    EvalCase(
      'lunch 15',
      'create',
      amounts: [15],
      type: 'expense',
      category: 'Food & Drinks',
    ),
    EvalCase(
      'coffee 4.50',
      'create',
      amounts: [4.5],
      type: 'expense',
      category: 'Food & Drinks',
    ),
    EvalCase(
      'uber 12',
      'create',
      amounts: [12],
      type: 'expense',
      category: 'Transport',
    ),
    EvalCase(
      'groceries 85',
      'create',
      amounts: [85],
      type: 'expense',
      category: 'Groceries',
    ),
    EvalCase(
      'rent 1200',
      'create',
      amounts: [1200],
      type: 'expense',
      category: 'Rent & Home',
    ),
    EvalCase(
      'salary 3000',
      'create',
      amounts: [3000],
      type: 'income',
      category: 'Salary',
    ),
    EvalCase('received 50 from john', 'create', amounts: [50], type: 'income'),
    EvalCase(
      'paid 20 for taxi',
      'create',
      amounts: [20],
      type: 'expense',
      category: 'Transport',
    ),
    EvalCase(
      'bought shoes 60',
      'create',
      amounts: [60],
      type: 'expense',
      category: 'Shopping',
    ),
    EvalCase(
      'spent 9 on snacks',
      'create',
      amounts: [9],
      type: 'expense',
      category: 'Food & Drinks',
    ),
    EvalCase(
      'got paid 2500',
      'create',
      amounts: [2500],
      type: 'income',
      category: 'Salary',
    ),
    EvalCase(
      'netflix 15.99',
      'create',
      amounts: [15.99],
      type: 'expense',
      category: 'Entertainment',
    ),
  ],
  // ---------------------------------------------------------------------
  'slang and typos': [
    EvalCase(
      'mkn siang 20rb',
      'create',
      amounts: [20000],
      type: 'expense',
      category: 'Food & Drinks',
    ),
    EvalCase(
      'bli kopi 15rb',
      'create',
      amounts: [15000],
      type: 'expense',
      category: 'Food & Drinks',
    ),
    EvalCase(
      'bayr listrik 200rb',
      'create',
      amounts: [200000],
      type: 'expense',
      category: 'Bills',
    ),
    EvalCase(
      'gjian 5jt',
      'create',
      amounts: [5000000],
      type: 'income',
      category: 'Salary',
    ),
    EvalCase(
      'jjan 10rb',
      'create',
      amounts: [10000],
      type: 'expense',
      category: 'Food & Drinks',
    ),
    EvalCase(
      'nongki 80rb',
      'create',
      amounts: [80000],
      type: 'expense',
      category: 'Food & Drinks',
    ),
    EvalCase(
      'ngopi 25rb',
      'create',
      amounts: [25000],
      type: 'expense',
      category: 'Food & Drinks',
    ),
  ],
  // ---------------------------------------------------------------------
  'savings, investing, transfers': [
    EvalCase(
      'nabung 500rb',
      'create',
      amounts: [500000],
      type: 'saving',
      category: 'Savings',
    ),
    EvalCase(
      'nabung buat liburan 300rb',
      'create',
      amounts: [300000],
      type: 'saving',
      category: 'Savings',
    ),
    EvalCase(
      'investasi reksadana 500rb',
      'create',
      amounts: [500000],
      type: 'investment',
      category: 'Stocks & Funds',
    ),
    EvalCase('tarik tunai 200rb', 'transfer', fields: {'amount': 200000.0}),
  ],
  // ---------------------------------------------------------------------
  'who owes whom': [
    EvalCase(
      'pinjam 100rb ke budi',
      'iou_create',
      fields: {'direction': 'payable', 'person': 'Budi', 'amount': 100000.0},
    ),
    EvalCase(
      'pinjam 50rb dari rudi',
      'iou_create',
      fields: {'direction': 'payable', 'person': 'Rudi'},
    ),
    EvalCase(
      'mau pinjam 100rb dari rudi',
      'iou_create',
      fields: {'direction': 'payable', 'person': 'Rudi'},
    ),
    EvalCase(
      'budi pinjam 200rb',
      'iou_create',
      fields: {'direction': 'receivable', 'person': 'Budi', 'amount': 200000.0},
    ),
    EvalCase(
      'Budi hutang 50rb',
      'iou_create',
      fields: {'direction': 'receivable', 'person': 'Budi'},
    ),
    EvalCase(
      'rudi utang 75rb',
      'iou_create',
      fields: {'direction': 'receivable', 'person': 'Rudi'},
    ),
    EvalCase(
      'bayar hutang ke andi 150rb',
      'iou_settle',
      fields: {'person': 'andi', 'amount': 150000.0},
    ),
    EvalCase(
      'bayar hutang 100rb ke budi',
      'iou_settle',
      fields: {'person': 'budi', 'amount': 100000.0},
    ),
    EvalCase(
      'bayar hutang ke budi 100rb',
      'iou_settle',
      fields: {'person': 'budi', 'amount': 100000.0},
    ),
    EvalCase(
      'bayar utang 50rb ke rudi pakai bca',
      'iou_settle',
      fields: {'person': 'rudi', 'amount': 50000.0},
    ),
    EvalCase('lunasin hutang budi', 'iou_settle', fields: {'person': 'budi'}),
    EvalCase(
      'budi udah bayar hutang',
      'iou_settle',
      fields: {'person': 'budi'},
    ),
    EvalCase(
      'patungan 4 orang 200rb',
      'split_bill',
      fields: {
        'totalAmount': 200000.0,
        'peopleCount': 4,
        'shareAmount': 50000.0,
      },
    ),
  ],
  // ---------------------------------------------------------------------
  'questions and commands': [
    EvalCase('saldo', 'summary'),
    EvalCase('berapa pengeluaran bulan ini', 'summary'),
    EvalCase(
      'total makan minggu ini',
      'query',
      fields: {'queryType': 'category', 'target': 'makan'},
    ),
    EvalCase(
      'pengeluaran terbesar bulan ini',
      'query',
      fields: {'queryType': 'top_expense'},
    ),
    EvalCase('sisa budget', 'query', fields: {'queryType': 'budget'}),
    EvalCase('safe to spend', 'query', fields: {'queryType': 'safe_spend'}),
    EvalCase('laporan bulan lalu pdf', 'report', fields: {'format': 'pdf'}),
    EvalCase('hapus transaksi terakhir', 'delete'),
    EvalCase('undo', 'delete'),
    EvalCase(
      'budget makan 1jt',
      'budget_set',
      fields: {'category': 'Food & Drinks', 'limit': 1000000.0},
    ),
    EvalCase(
      'set budget transport 500rb',
      'budget_set',
      fields: {'category': 'Transport', 'limit': 500000.0},
    ),
    EvalCase(
      'cicilan hp 600rb 6 bulan',
      'installment_create',
      fields: {'title': 'hp', 'monthlyAmount': 600000.0, 'totalMonths': 6},
    ),
    EvalCase(
      'tambah cicilan laptop 1jt x 12',
      'installment_create',
      fields: {
        'title': 'laptop',
        'monthlyAmount': 1000000.0,
        'totalMonths': 12,
      },
    ),
    EvalCase('bayar cicilan hp', 'installment_pay', fields: {'target': 'hp'}),
    EvalCase(
      'kurs usd 16500',
      'fx_rate',
      fields: {'code': 'USD', 'perUnit': 16500.0},
    ),
  ],
  // ---------------------------------------------------------------------
  'dates and several items': [
    EvalCase(
      'kemarin makan 30rb',
      'create',
      amounts: [30000],
      type: 'expense',
      category: 'Food & Drinks',
    ),
    EvalCase(
      'tadi pagi kopi 15rb',
      'create',
      amounts: [15000],
      type: 'expense',
      category: 'Food & Drinks',
    ),
    EvalCase(
      '2 hari lalu bensin 40rb',
      'create',
      amounts: [40000],
      type: 'expense',
      category: 'Fuel',
    ),
    EvalCase(
      'senin lalu parkir 5rb',
      'create',
      amounts: [5000],
      type: 'expense',
      category: 'Transport',
    ),
    EvalCase(
      'tanggal 5 beli buku 80rb',
      'create',
      amounts: [80000],
      type: 'expense',
      category: 'Education',
    ),
    EvalCase(
      'makan 20rb, kopi 15rb, parkir 3rb',
      'create',
      amounts: [20000, 15000, 3000],
      type: 'expense',
    ),
    EvalCase(
      'beli sayur 15rb dan ikan 25rb',
      'create',
      amounts: [15000, 25000],
      type: 'expense',
      category: 'Groceries',
    ),
  ],
  // ---------------------------------------------------------------------
  'small talk is not an entry': [
    EvalCase('halo', 'unknown'),
    EvalCase('terima kasih', 'unknown'),
    EvalCase('oke', 'unknown'),
    EvalCase('makan', 'unknown'),
    EvalCase('gimana kabarmu', 'unknown'),
  ],
};
