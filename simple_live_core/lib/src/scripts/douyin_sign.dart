import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';

class DouyinSign {
  static const String defaultUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; WOW64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/116.0.5845.97 Safari/537.36 Core/1.116.567.400 QQBrowser/19.7.6764.400';

  static const String _windowEnvStr =
      '1536|747|1536|834|0|30|0|0|1536|834|1536|864|1525|747|24|24|Win32';

  static String getAbogusUrl(String url, String userAgent) {
    return getAbogusUrlWithMsToken(url, userAgent);
  }

  static String getAbogusUrlWithMsToken(
    String url,
    String userAgent, {
    String? msToken,
  }) {
    final uri = Uri.parse(url);
    final queryParameters = Map<String, String>.from(uri.queryParameters);
    final existingMsToken = queryParameters['msToken']?.trim();
    final effectiveMsToken = (msToken != null && msToken.trim().isNotEmpty)
        ? msToken.trim()
        : (existingMsToken != null && existingMsToken.isNotEmpty)
            ? existingMsToken
            : generateMsToken(107);
    queryParameters['msToken'] = effectiveMsToken;
    queryParameters.remove('a_bogus');

    final updatedUri = uri.replace(queryParameters: queryParameters);
    final params = updatedUri.query;
    final aBogus = generateABogus(params, userAgent);
    queryParameters['a_bogus'] = aBogus;
    return uri.replace(queryParameters: queryParameters).toString();
  }

  static String generateABogus(
    String params,
    String userAgent, {
    int? startTimeMs,
    int? endTimeMs,
    List<int>? fixedRandoms,
  }) {
    final randomPart = _generateRandomBytes(fixedRandoms);
    final rc4Part = _generateRc4BbBytes(
      params,
      userAgent,
      _windowEnvStr,
      startTimeMs: startTimeMs,
      endTimeMs: endTimeMs,
    );
    final combined = <int>[...randomPart, ...rc4Part];
    return '${_resultEncrypt(combined, 's4')}=';
  }

  static List<int> _rc4EncryptBytes(List<int> plaintext, List<int> key) {
    final s = List<int>.generate(256, (i) => i);
    var j = 0;
    for (var i = 0; i < 256; i++) {
      j = (j + s[i] + key[i % key.length]) % 256;
      final tmp = s[i];
      s[i] = s[j];
      s[j] = tmp;
    }
    var i = 0;
    j = 0;
    final out = List<int>.filled(plaintext.length, 0);
    for (var k = 0; k < plaintext.length; k++) {
      i = (i + 1) % 256;
      j = (j + s[i]) % 256;
      final tmp = s[i];
      s[i] = s[j];
      s[j] = tmp;
      final t = (s[i] + s[j]) % 256;
      out[k] = (s[t] ^ plaintext[k]) & 0xFF;
    }
    return out;
  }

  static int _rotl32(int e, int r) {
    final x = e & 0xFFFFFFFF;
    final shift = r % 32;
    if (shift == 0) return x;
    return (((x << shift) & 0xFFFFFFFF) | (x >> (32 - shift))) & 0xFFFFFFFF;
  }

  static int _tj(int j) => j < 16 ? 2043430169 : 2055708042;

  static int _ff(int j, int x, int y, int z) =>
      j < 16 ? ((x ^ y ^ z) & 0xFFFFFFFF) : (((x & y) | (x & z) | (y & z)) & 0xFFFFFFFF);

  static int _gg(int j, int x, int y, int z) =>
      j < 16 ? ((x ^ y ^ z) & 0xFFFFFFFF) : (((x & y) | ((~x & 0xFFFFFFFF) & z)) & 0xFFFFFFFF);

  static List<int> _sm3SumBytes(List<int> input) {
    final reg = <int>[
      1937774191,
      1226093241,
      388252375,
      3666478592,
      2842636476,
      372324522,
      3817729613,
      2969243214,
    ];

    void compress(List<int> block) {
      final w = List<int>.filled(132, 0);
      for (var t = 0; t < 16; t++) {
        w[t] = (((block[4 * t] & 0xFF) << 24) |
                ((block[4 * t + 1] & 0xFF) << 16) |
                ((block[4 * t + 2] & 0xFF) << 8) |
                (block[4 * t + 3] & 0xFF)) &
            0xFFFFFFFF;
      }
      for (var n = 16; n < 68; n++) {
        var a = (w[n - 16] ^ w[n - 9] ^ _rotl32(w[n - 3], 15)) & 0xFFFFFFFF;
        a = (a ^ _rotl32(a, 15) ^ _rotl32(a, 23)) & 0xFFFFFFFF;
        w[n] = (a ^ _rotl32(w[n - 13], 7) ^ w[n - 6]) & 0xFFFFFFFF;
      }
      for (var n = 0; n < 64; n++) {
        w[n + 68] = (w[n] ^ w[n + 4]) & 0xFFFFFFFF;
      }

      final v = List<int>.from(reg);
      for (var c = 0; c < 64; c++) {
        var ss1 = (_rotl32(v[0], 12) + v[4] + _rotl32(_tj(c), c)) & 0xFFFFFFFF;
        ss1 = _rotl32(ss1, 7);
        final ss2 = (ss1 ^ _rotl32(v[0], 12)) & 0xFFFFFFFF;
        final tt1 = (_ff(c, v[0], v[1], v[2]) + v[3] + ss2 + w[c + 68]) & 0xFFFFFFFF;
        final tt2 = (_gg(c, v[4], v[5], v[6]) + v[7] + ss1 + w[c]) & 0xFFFFFFFF;
        v[3] = v[2];
        v[2] = _rotl32(v[1], 9);
        v[1] = v[0];
        v[0] = tt1;
        v[7] = v[6];
        v[6] = _rotl32(v[5], 19);
        v[5] = v[4];
        v[4] = (tt2 ^ _rotl32(tt2, 9) ^ _rotl32(tt2, 17)) & 0xFFFFFFFF;
      }
      for (var l = 0; l < 8; l++) {
        reg[l] = (reg[l] ^ v[l]) & 0xFFFFFFFF;
      }
    }

    final chunk = List<int>.from(input);
    final bitLen = input.length * 8;
    chunk.add(0x80);
    while (chunk.length % 64 != 56) {
      chunk.add(0);
    }
    final high = bitLen ~/ 4294967296;
    final low = bitLen & 0xFFFFFFFF;
    for (var i = 0; i < 4; i++) {
      chunk.add((high >> (8 * (3 - i))) & 0xFF);
    }
    for (var i = 0; i < 4; i++) {
      chunk.add((low >> (8 * (3 - i))) & 0xFF);
    }

    for (var f = 0; f < chunk.length; f += 64) {
      compress(chunk.sublist(f, f + 64));
    }

    final out = List<int>.filled(32, 0);
    for (var f = 0; f < 8; f++) {
      var c = reg[f];
      out[4 * f + 3] = c & 0xFF;
      c >>= 8;
      out[4 * f + 2] = c & 0xFF;
      c >>= 8;
      out[4 * f + 1] = c & 0xFF;
      c >>= 8;
      out[4 * f] = c & 0xFF;
    }
    return out;
  }

  static List<int> _sm3SumString(String s) => _sm3SumBytes(utf8.encode(s));

  static String _resultEncrypt(List<int> bytes, String tableKey) {
    const tables = <String, String>{
      's0': 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=',
      's1': 'Dkdpgh4ZKsQB80/Mfvw36XI1R25+WUAlEi7NLboqYTOPuzmFjJnryx9HVGcaStCe=',
      's2': 'Dkdpgh4ZKsQB80/Mfvw36XI1R25-WUAlEi7NLboqYTOPuzmFjJnryx9HVGcaStCe=',
      's3': 'ckdp1h4ZKsUB80/Mfvw36XIgR25+WQAlEi7NLboqYTOPuzmFjJnryx9HVGDaStCe',
      's4': 'Dkdpgh2ZmsQB80/MfvV36XI1R45-WUAlEixNLwoqYTOPuzKFjJnry79HbGcaStCe',
    };
    final alphabet = tables[tableKey]!;

    int getLongInt(int round) {
      final idx = round * 3;
      final b0 = idx < bytes.length ? (bytes[idx] & 0xFF) : 0;
      final b1 = (idx + 1) < bytes.length ? (bytes[idx + 1] & 0xFF) : 0;
      final b2 = (idx + 2) < bytes.length ? (bytes[idx + 2] & 0xFF) : 0;
      return (b0 << 16) | (b1 << 8) | b2;
    }

    final sb = StringBuffer();
    var lound = 0;
    var longInt = getLongInt(lound);
    final limit = (bytes.length / 3.0) * 4.0;
    for (var i = 0; i < limit; i++) {
      final curRound = i ~/ 4;
      if (curRound != lound) {
        lound = curRound;
        longInt = getLongInt(lound);
      }
      final key = i % 4;
      int tempInt;
      switch (key) {
        case 0:
          tempInt = (longInt & 16515072) >> 18;
          break;
        case 1:
          tempInt = (longInt & 258048) >> 12;
          break;
        case 2:
          tempInt = (longInt & 4032) >> 6;
          break;
        default:
          tempInt = longInt & 63;
          break;
      }
      sb.write(alphabet[tempInt]);
    }
    return sb.toString();
  }

  static List<int> _generRandom(int randomVal, List<int> option) {
    return <int>[
      (randomVal & 255 & 170) | (option[0] & 85),
      (randomVal & 255 & 85) | (option[0] & 170),
      ((randomVal >> 8) & 255 & 170) | (option[1] & 85),
      ((randomVal >> 8) & 255 & 85) | (option[1] & 170),
    ];
  }

  static List<int> _generateRandomBytes(List<int>? fixedRandoms) {
    final rng = Random();
    final r0 = fixedRandoms != null ? fixedRandoms[0] : (rng.nextDouble() * 10000).floor();
    final r1 = fixedRandoms != null ? fixedRandoms[1] : (rng.nextDouble() * 10000).floor();
    final r2 = fixedRandoms != null ? fixedRandoms[2] : (rng.nextDouble() * 10000).floor();
    return <int>[
      ..._generRandom(r0, const [3, 45]),
      ..._generRandom(r1, const [1, 0]),
      ..._generRandom(r2, const [1, 5]),
    ];
  }

  static List<int> _generateRc4BbBytes(
    String urlSearchParams,
    String userAgent,
    String windowEnvStr, {
    String suffix = 'cus',
    List<int> arguments = const [0, 1, 14],
    int? startTimeMs,
    int? endTimeMs,
  }) {
    final startTime = startTimeMs ?? DateTime.now().millisecondsSinceEpoch;
    final urlParamsHash = _sm3SumBytes(_sm3SumString('$urlSearchParams$suffix'));
    final cusHash = _sm3SumBytes(_sm3SumString(suffix));
    final uaRc4 = _rc4EncryptBytes(userAgent.codeUnits, const [0, 1, 14]);
    final uaEncrypted = _resultEncrypt(uaRc4, 's3');
    final uaHash = _sm3SumString(uaEncrypted);
    final endTime = endTimeMs ?? DateTime.now().millisecondsSinceEpoch;

    final b16 = startTime;
    final b10 = endTime;
    const b8 = 3;
    const b18 = 44;
    const pageId = 6241;
    const aid = 6383;

    final b20 = (b16 >> 24) & 255;
    final b21 = (b16 >> 16) & 255;
    final b22 = (b16 >> 8) & 255;
    final b23 = b16 & 255;
    final b24 = (b16 ~/ 4294967296) & 0xFFFFFFFF;
    final b25 = (b16 ~/ (4294967296 * 256)) & 0xFFFFFFFF;

    final b26 = (arguments[0] >> 24) & 255;
    final b27 = (arguments[0] >> 16) & 255;
    final b28 = (arguments[0] >> 8) & 255;
    final b29 = arguments[0] & 255;

    final b30 = (arguments[1] ~/ 256) & 255;
    final b31 = (arguments[1] % 256) & 255;
    final b32 = (arguments[1] >> 24) & 255;
    final b33 = (arguments[1] >> 16) & 255;

    final b34 = (arguments[2] >> 24) & 255;
    final b35 = (arguments[2] >> 16) & 255;
    final b36 = (arguments[2] >> 8) & 255;
    final b37 = arguments[2] & 255;

    final b38 = urlParamsHash[21];
    final b39 = urlParamsHash[22];
    final b40 = cusHash[21];
    final b41 = cusHash[22];
    final b42 = uaHash[23];
    final b43 = uaHash[24];

    final b44 = (b10 >> 24) & 255;
    final b45 = (b10 >> 16) & 255;
    final b46 = (b10 >> 8) & 255;
    final b47 = b10 & 255;
    final b48 = b8;
    final b49 = (b10 ~/ 4294967296) & 0xFFFFFFFF;
    final b50 = (b10 ~/ (4294967296 * 256)) & 0xFFFFFFFF;

    final b52 = (pageId >> 24) & 255;
    final b53 = (pageId >> 16) & 255;
    final b54 = (pageId >> 8) & 255;
    final b55 = pageId & 255;

    final b57 = aid & 255;
    final b58 = (aid >> 8) & 255;
    final b59 = (aid >> 16) & 255;
    final b60 = (aid >> 24) & 255;

    final windowEnvList = windowEnvStr.codeUnits;
    final b64 = windowEnvList.length;
    final b65 = b64 & 255;
    final b66 = (b64 >> 8) & 255;
    const b70 = 0;
    const b71 = 0;

    final b72 = (b18 ^ b20 ^ b26 ^ b30 ^ b38 ^ b40 ^ b42 ^ b21 ^ b27 ^ b31 ^
            b35 ^ b39 ^ b41 ^ b43 ^ b22 ^ b28 ^ b32 ^ b36 ^ b23 ^ b29 ^ b33 ^
            b37 ^ b44 ^ b45 ^ b46 ^ b47 ^ b48 ^ b49 ^ b50 ^ b24 ^ b25 ^ b52 ^
            b53 ^ b54 ^ b55 ^ b57 ^ b58 ^ b59 ^ b60 ^ b65 ^ b66 ^ b70 ^ b71) &
        255;

    final bb = <int>[
      b18, b20, b52, b26, b30, b34, b58, b38, b40, b53, b42, b21, b27, b54, b55, b31,
      b35, b57, b39, b41, b43, b22, b28, b32, b60, b36, b23, b29, b33, b37, b44, b45,
      b59, b46, b47, b48, b49, b50, b24, b25, b65, b66, b70, b71,
      ...windowEnvList,
      b72,
    ];
    return _rc4EncryptBytes(bb, const [121]);
  }

  static String getSignature(String roomId, String uniqueId) {
    return getMsStub(roomId, uniqueId);
  }

  static String getMsStub(String roomId, String uniqueId) {
    final params = <String, dynamic>{
      'live_id': '1',
      'aid': '6383',
      'version_code': 180800,
      'webcast_sdk_version': '1.3.0',
      'room_id': roomId,
      'sub_room_id': '',
      'sub_channel_id': '',
      'did_rule': '3',
      'user_unique_id': uniqueId,
      'device_platform': 'web',
      'device_type': '',
      'ac': '',
      'identity': 'audience',
    };
    final sigParams = params.entries.map((e) => '${e.key}=${e.value}').join(',');
    return md5.convert(sigParams.codeUnits).toString();
  }

  static String generateMsToken(int length) {
    const characters =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    final random = Random.secure();
    return List.generate(
      length,
      (_) => characters[random.nextInt(characters.length)],
    ).join('');
  }
}
