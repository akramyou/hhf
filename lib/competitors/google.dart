import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../src/model.dart';
import '../src/style.dart';
import 'matching.dart';
import 'scan.dart';
import 'venue.dart';

enum SearchMaps {
  open('OpenStreetMap وOverture'),
  google('Google Maps'),
  both('كلاهما');

  const SearchMaps(this.label);
  final String label;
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
