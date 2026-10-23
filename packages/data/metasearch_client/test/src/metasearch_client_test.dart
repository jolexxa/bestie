import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:metasearch_client/metasearch_client.dart';
import 'package:test/test.dart';

void main() {
  MetasearchClient clientReturning(
    Future<http.Response> Function(http.Request request) respond,
  ) => MetasearchClient(client: MockClient(respond));

  test('routes web search through the injected transport', () async {
    var calls = 0;
    final client = clientReturning((_) async {
      calls++;
      return http.Response('<html></html>', 200);
    });

    final results = await client.searchWeb('cows', maxResults: 3);

    expect(calls, greaterThan(0));
    expect(results, isEmpty);
  });

  test('routes news search through the injected transport', () async {
    var calls = 0;
    final client = clientReturning((_) async {
      calls++;
      return http.Response('<html></html>', 200);
    });

    final results = await client.searchNews(
      'cows',
      maxResults: 3,
      window: NewsWindow.day,
    );

    expect(calls, greaterThan(0));
    expect(results, isEmpty);
  });

  test('reports a page it could not be served as no results', () async {
    final client = clientReturning((_) async => http.Response('nope', 500));

    expect(await client.searchWeb('cows', maxResults: 3), isEmpty);
  });

  test('reads a web hit into a result', () async {
    final client = clientReturning((request) async {
      if (request.url.host != 'en.wikipedia.org') {
        return http.Response('', 500);
      }
      return http.Response(
        [
          '<div class="mw-search-result">',
          '<div class="mw-search-result-heading">',
          '<a href="/wiki/Cattle">Cattle</a></div>',
          '<div class="searchresult">Large domesticated bovines</div>',
          '</div>',
        ].join(),
        200,
      );
    });

    final results = await client.searchWeb('cows', maxResults: 3);

    expect(results, hasLength(1));
    expect(results.single.title, 'Cattle');
    expect(results.single.url, 'https://en.wikipedia.org/wiki/Cattle');
    expect(results.single.snippet, 'Large domesticated bovines');
  });

  group('news', () {
    final timeLimits = <String?>[];

    MetasearchClient newsClient() => clientReturning((request) async {
      if (request.url.host != 'duckduckgo.com') {
        return http.Response('', 500);
      }
      if (request.url.path != '/news.js') {
        return http.Response('<script>vqd="4-123"</script>', 200);
      }
      timeLimits.add(request.url.queryParameters['df']);
      return http.Response(
        jsonEncode({
          'results': [
            {
              'title': 'Cows win prize',
              'excerpt': 'A herd took first place.',
              'url': 'https://news.example/cows',
              'source': 'Farm Daily',
              'date': '2024-05-01T12:00:00Z',
            },
          ],
        }),
        200,
      );
    });

    setUp(timeLimits.clear);

    test('reads a news hit with who published it and when', () async {
      final results = await newsClient().searchNews(
        'cows',
        maxResults: 3,
        window: NewsWindow.day,
      );

      expect(results, hasLength(1));
      final hit = results.single;
      expect(hit.title, 'Cows win prize');
      expect(hit.url, 'https://news.example/cows');
      expect(hit.snippet, 'A herd took first place.');
      expect(hit.source, 'Farm Daily');
      expect(hit.published, DateTime.utc(2024, 5, 1, 12));
    });

    test('asks for news from the window it was given', () async {
      final client = newsClient();
      for (final window in NewsWindow.values) {
        await client.searchNews('cows', maxResults: 3, window: window);
      }

      expect(timeLimits, ['d', 'w', 'm']);
    });
  });
}
