import 'dart:io';
import 'dart:async';
import 'package:http/http.dart' as http;

class Station {
  final String name;
  final List<String> urls;
  Station(this.name, this.urls);
}

Future<void> main() async {
  final file = File('assets/data/playlist.m3u');
  if (!await file.exists()) {
    print('Плейлист не знайдено!');
    return;
  }

  print('Читання плейлиста...');
  final lines = await file.readAsLines();
  final Map<String, Station> stationMap = {};
  final Set<String> seenUrls = {};

  for (var i = 0; i < lines.length; i++) {
    if (lines[i].startsWith('#EXTINF:')) {
      if (i + 1 < lines.length && lines[i + 1].startsWith('http')) {
        final name = _extractName(lines[i]);
        final url = lines[i + 1].trim();

        if (!seenUrls.contains(url)) {
          seenUrls.add(url);
          if (stationMap.containsKey(name)) {
            stationMap[name]!.urls.add(url);
          } else {
            stationMap[name] = Station(name, [url]);
          }
        }
        i++;
      }
    }
  }

  final allStations = stationMap.values.toList();
  print('Знайдено ${allStations.length} станцій. Починаю перевірку...');

  final List<Station> workingStations = [];
  final int batchSize = 10;

  for (var i = 0; i < allStations.length; i += batchSize) {
    final end = (i + batchSize < allStations.length)
        ? i + batchSize
        : allStations.length;
    final batch = allStations.sublist(i, end);

    final results = await Future.wait(batch.map((s) => checkStation(s)));

    for (var j = 0; j < results.length; j++) {
      if (results[j] != null) {
        workingStations.add(results[j]!);
      }
    }

    print(
      'Перевірено ${end}/${allStations.length} станцій. Робочих: ${workingStations.length}',
    );
  }

  print('\\nПеревірка завершена. Робочих: ${workingStations.length}');

  final output = File('assets/data/playlist.m3u');
  final sink = output.openWrite();
  sink.writeln('#EXTM3U');

  for (final s in workingStations) {
    for (final url in s.urls) {
      sink.writeln('#EXTINF:-1 group-title="Україна",${s.name}');
      sink.writeln(url);
    }
  }

  await sink.close();
  print('\\nГотово! Залишилося ${workingStations.length} робочих станцій.');
}

String _extractName(String extinf) {
  final commaIndex = extinf.lastIndexOf(',');
  if (commaIndex != -1) {
    return extinf.substring(commaIndex + 1).trim();
  }
  return extinf;
}

Future<Station?> checkStation(Station s) async {
  for (final url in s.urls) {
    final workingUrl = await checkUrl(url);
    if (workingUrl != null) {
      return Station(s.name, [workingUrl]);
    }
  }
  return null;
}

Future<String?> checkUrl(String url) async {
  try {
    final uri = Uri.parse(url);
    final client = http.Client();

    final request = http.Request('GET', uri);
    request.headers['User-Agent'] = 'VLC/3.0.18';
    request.headers['Accept'] = '*/*';

    final response = await client
        .send(request)
        .timeout(const Duration(seconds: 10));

    if (response.statusCode >= 200 && response.statusCode < 400) {
      final ct = response.headers['content-type']?.toLowerCase() ?? '';
      final cl = response.headers['content-length'] ?? '';

      if (ct.contains('audio') ||
          ct.contains('mpeg') ||
          ct.contains('mp3') ||
          ct.contains('aac') ||
          ct.contains('ogg') ||
          ct.contains('stream') ||
          url.contains('.m3u8') ||
          url.contains('.m3u') ||
          url.contains('.mp3') ||
          url.contains('.aac') ||
          url.contains('.flac') ||
          (cl.isNotEmpty && int.tryParse(cl) != null && int.parse(cl) > 0)) {
        client.close();
        return url;
      }

      if (response.contentLength == null || response.contentLength! > 1000) {
        client.close();
        return url;
      }
    }

    client.close();
  } catch (e) {}
  return null;
}
