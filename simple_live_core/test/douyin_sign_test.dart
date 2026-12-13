import 'package:simple_live_core/src/scripts/douyin_sign.dart';
import 'package:test/test.dart';

void main() {
  group('DouyinSign pure Dart a_bogus', () {
    test('matches reference JS output bit-for-bit with fixed seed', () {
      const params =
          'aid=6383&app_name=douyin_web&live_id=1&device_platform=web&language=zh-CN&msToken=testtoken123456';
      const ua =
          'Mozilla/5.0 (Windows NT 10.0; WOW64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/116.0.5845.97 Safari/537.36 Core/1.116.567.400 QQBrowser/19.7.6764.400';

      final result = DouyinSign.generateABogus(
        params,
        ua,
        startTimeMs: 1797150000123,
        endTimeMs: 1797150000123,
        fixedRandoms: [1234, 5678, 9012],
      );

      expect(
        result,
        equals(
          'E7mhBdugDifihdWk5AOLfY3q6Up3Y2gM0trEMD2f7dvw0639HMPa9exoCVUve1EjFT/nIeYjy4hbT3ohrQ2y8qwf9W0L/25gsDSkKl12so0j53inCLf/E0iE5hsAtFH8svr4iKi8owICSYyhldAJ5kIlO62-zo0/9Iu=',
        ),
      );
    });

    test('appends msToken and a_bogus to request URL', () {
      final signed = DouyinSign.getAbogusUrl(
        'https://live.douyin.com/webcast/room/web/enter/?aid=6383&web_rid=123456',
        DouyinSign.defaultUserAgent,
      );
      final uri = Uri.parse(signed);
      expect(uri.queryParameters['msToken'], isNotEmpty);
      expect(uri.queryParameters['a_bogus'], isNotEmpty);
      expect(uri.queryParameters['a_bogus']!.endsWith('='), isTrue);
    });
  });
}
