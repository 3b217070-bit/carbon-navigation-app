import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:charset_converter/charset_converter.dart';

class CpcPriceFetcher {
  // 中油油價公告頁面
  static const String _url = 'https://www.cpc.com.tw/zh-tw/price';

  /// 嘗試從中油網站取得最新油價。
  /// 成功回傳含有各油種價格的 Map，失敗或解析不到回傳 null。
  static Future<Map<String, double>?> fetchLatest() async {
    try {
      final response = await http.get(
        Uri.parse(_url),
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Linux; Android 10; Mobile) AppleWebKit/537.36',
          'Accept-Language': 'zh-TW,zh;q=0.9',
          'Accept': 'text/html,application/xhtml+xml',
        },
      ).timeout(const Duration(seconds: 12));

      if (response.statusCode != 200) return null;

      // 優先用 UTF-8，若失敗改用 Big5（中油網站可能是 Big5）
      String body;
      try {
        body = utf8.decode(response.bodyBytes);
      } catch (_) {
        try {
          body = await CharsetConverter.decode('Big5', response.bodyBytes);
        } catch (_) {
          return null;
        }
      }

      return _parsePrices(body);
    } catch (_) {
      return null;
    }
  }

  static Map<String, double>? _parsePrices(String html) {
    final prices = <String, double>{};

    // 每組：油種關鍵字 → 多個備用 regex（由精確到寬鬆）
    final patterns = <String, List<RegExp>>{
      '92': [
        RegExp(r'92無鉛[^0-9]{0,30}?(\d{2}\.\d{1,2})'),
        RegExp(r'>92<[^0-9]{0,50}?(\d{2}\.\d{1,2})'),
        RegExp(r'92[^\d]{1,30}(\d{2}\.\d{1,2})'),
      ],
      '95': [
        RegExp(r'95無鉛[^0-9]{0,30}?(\d{2}\.\d{1,2})'),
        RegExp(r'>95<[^0-9]{0,50}?(\d{2}\.\d{1,2})'),
        RegExp(r'95[^\d]{1,30}(\d{2}\.\d{1,2})'),
      ],
      '98': [
        RegExp(r'98無鉛[^0-9]{0,30}?(\d{2}\.\d{1,2})'),
        RegExp(r'>98<[^0-9]{0,50}?(\d{2}\.\d{1,2})'),
        RegExp(r'98[^\d]{1,30}(\d{2}\.\d{1,2})'),
      ],
      '柴油': [
        RegExp(r'超級柴油[^0-9]{0,30}?(\d{2}\.\d{1,2})'),
        RegExp(r'柴油[^0-9]{0,40}?(\d{2}\.\d{1,2})'),
      ],
    };

    for (final entry in patterns.entries) {
      for (final re in entry.value) {
        final match = re.firstMatch(html);
        if (match != null) {
          final price = double.tryParse(match.group(1)!);
          // 合理範圍：台灣油價約 20–55 元/公升
          if (price != null && price >= 20 && price <= 55) {
            prices[entry.key] = price;
            break;
          }
        }
      }
    }

    // 至少解析到兩個油種才算成功
    return prices.length >= 2 ? prices : null;
  }
}
