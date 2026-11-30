import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../src/model.dart';
import '../src/style.dart';
import 'matching.dart';
import 'scan.dart';
import 'venue.dart';

enum GoogleTrialMode {
  address('الأسماء والعناوين'),
  details('العناوين والتفاصيل'),
  fast('العرض السريع');

  const GoogleTrialMode(this.label);
  final String label;

  Map<String, String> project(Map<String, String> record) => {
    for (final field in [
      'الاسم',
      'العنوان',
      if (this != address) ...['التصنيف', 'الوصف'],
      if (this == details) ...['ساعات العمل', 'الموقع الإلكتروني'],
    ])
      field: ?record[field],
  };
}

class GoogleTrial extends StatefulWidget {
  const GoogleTrial({super.key});

  @override
  State<GoogleTrial> createState() => _GoogleTrialState();
}

class _GoogleTrialState extends State<GoogleTrial> {
  final modes = {GoogleTrialMode.address};
  static const fixture = {
    'الاسم': 'متجر للتجربة',
    'العنوان': 'شارع تجريبي، حي تجريبي',
    'التصنيف': 'بقالة',
    'الوصف': 'نموذج لبطاقة نشاط',
    'ساعات العمل': 'السبت ٩ ص – ٩ م',
    'الموقع الإلكتروني': 'example.org',
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('معاينة أوضاع Google Maps')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Heading(
            'اختبار عرض الحقول',
            subtitle: 'بيانات محلية افتراضية لمقارنة الأوضاع. لا تُضاف إلى نتائج المسح.',
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            children: [
              for (final mode in GoogleTrialMode.values)
                FilterChip(
                  label: Text(mode.label),
                  selected: modes.contains(mode),
                  onSelected: (v) => setState(() {
                    if (v) {
                      modes.add(mode);
                    } else {
                      modes.remove(mode);
                    }
                  }),
                ),
            ],
          ),
          for (final mode in modes)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Heading(mode.label),
                    for (final item in mode.project(fixture).entries)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(item.value),
                        subtitle: Text(item.key),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class GoogleSearches extends StatefulWidget {
  const GoogleSearches(this.scope, this.terms, this.sectors, {super.key});
  final ScanScope scope;
  final List<SearchTerm> terms;
  final Set<Sector> sectors;
  @override
  State<GoogleSearches> createState() => _GoogleSearchesState();
}

class _GoogleSearchesState extends State<GoogleSearches> {
  final opened = <String>{};
  int? pending;

  Future<void> _open(String phrase, int index) async {
    setState(() => pending = index);
    try {
      final scope = widget.scope;
      final center = scope.point ?? scope.bounds.center;
      final query = scope.hara != null
          ? '$phrase، ${scope.title}'
          : '$phrase near ${coordinate(center)}';
      final url = Uri.https('www.google.com', '/maps/search/', {
        'api': '1',
        'query': query,
      });
      final sent = await launchUrl(url, mode: LaunchMode.externalApplication);
      if (mounted) {
        if (sent) {
          setState(() => opened.add(phrase));
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تعذر فتح Google Maps.')),
          );
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('تعذر فتح Google Maps.')));
      }
    } finally {
      if (mounted) setState(() => pending = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final phrases = {
      ...widget.terms.map((t) => t.original),
      if (widget.terms.isEmpty) ...widget.sectors.map((s) => s.label),
    }.toList();
    return Scaffold(
      appBar: AppBar(title: const Text('بحث Google Maps')),
      body: SafeArea(
        top: false,
        child: ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: phrases.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Heading(
                        widget.scope.title,
                        subtitle: 'افتح كل عبارة في تطبيق أو موقع Google Maps.',
                      ),
                      const Text(
                        'تُعرض نتائج Google هناك. حصر المنشآت داخل المضلع وحفظ النتائج الآليان متاحان في وضع الخرائط المفتوحة.',
                      ),
                    ],
                  ),
                ),
              );
            }
            final phrase = phrases[i - 1], seen = opened.contains(phrase);
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Panel(
                padding: EdgeInsets.zero,
                child: ListTile(
                  leading: Icon(
                    seen ? Icons.check_circle_outline : Icons.search,
                    color: moss,
                  ),
                  title: Text(phrase),
                  subtitle: Text(seen ? 'فُتح في Google Maps' : 'جاهز للبحث'),
                  trailing: pending == i - 1
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.open_in_new),
                  onTap: pending == null ? () => _open(phrase, i - 1) : null,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
