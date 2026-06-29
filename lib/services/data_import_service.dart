import 'dart:convert';
import 'dart:typed_data';
import 'package:csv/csv.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:charset_converter/charset_converter.dart'; // 🌟 這次絕對真實存在的手機原生解碼套件

class DataImportService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  // 類別層級變數，用來收集所有檔案中的廠牌（不會重複）
  final Set<String> _allBrands = {};

  // 🌟 台灣車廠品牌自動翻譯字典
  String _normalizeBrand(String rawBrand, String modelName) {
    String b = rawBrand.split('(')[0].split('（')[0].split('註')[0].replaceAll(RegExp(r'\s+'), '').toUpperCase();
    String m = modelName.toUpperCase();

    // 過濾無效資料
    if (b.contains('無核發') || b.contains('無資料') || b.isEmpty) return 'INVALID';

    // 處理代工與代理商名稱轉換
    if (b.contains('三陽')) {
      // 三陽有做機車，也有代工 HYUNDAI
      if (m.contains('ELANTRA') || m.contains('TUCSON') || m.contains('SANTA') || m.contains('PORTER') || m.contains('VENUE') || m.contains('CUSTIN') || m.contains('STARIA') || m.contains('KONA')) {
        return 'HYUNDAI (現代/三陽)';
      }
      return 'SYM (三陽機車)';
    }
    if (b.contains('國瑞') || b.contains('和泰')) return 'TOYOTA / LEXUS (和泰)';
    if (b.contains('福特六和')) return 'FORD (福特六和)';
    if (b.contains('中華')) {
      if (m.contains('LANCER') || m.contains('OUTLANDER') || m.contains('COLT') || m.contains('ZINGER') || m.contains('DELICA') || m.contains('ECLIPSE')) {
        return 'MITSUBISHI (三菱/中華)';
      }
      if (m.contains('MG') || m.contains('HS') || m.contains('ZS')) return 'MG (中華)';
      return 'CMC (中華汽車)';
    }
    if (b.contains('裕隆')) return 'NISSAN / INFINITI (裕隆)';
    if (b.contains('台灣本田')) return 'HONDA (台灣本田)';
    if (b.contains('台灣山葉')) return 'YAMAHA (台灣山葉)';
    if (b.contains('光陽')) return 'KYMCO (光陽)';
    if (b.contains('睿能') || b.contains('GOGORO')) return 'GOGORO';
    if (b.contains('奧迪') || b == 'AUDI') return 'AUDI';

    return b; // 如果沒有在字典裡，就保持原樣
  }

  Future<void> importEverything() async {
    _allBrands.clear(); // 每次開始前先清空

    final String listContent = await rootBundle.loadString('assets/data/file_list.txt');
    List<String> paths = listContent.split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .map((line) => 'assets/data/$line')
        .toList();

    print("🚀 準備匯入 ${paths.length} 個檔案...");

    for (int i = 0; i < paths.length; i++) {
      print("正在處理第 ${i + 1}/${paths.length}: ${paths[i]}");
      await processAndUpload(paths[i]);
    }

    // 當所有檔案都跑完後，最後執行一次索引更新
    await _updateBrandIndex();

    print("🏁 全部匯入程序執行完畢！");
  }

  Future<void> processAndUpload(String assetPath) async {
    // 遇到無資料的檔案，直接跳過！
    if (assetPath.contains('無車型資料') || assetPath.contains('本月無')) {
      print("⏭️ 略過空檔案: ${assetPath.split('/').last}");
      return;
    }

    try {
      final ByteData data = await rootBundle.load(assetPath);
      final Uint8List bytes = data.buffer.asUint8List();

      String decodedContent;
      try {
        // 1. 現代檔案：嘗試 UTF-8
        decodedContent = utf8.decode(bytes);
      } catch (_) {
        try {
          // 2. 台灣政府傳統檔案：呼叫 Android/iOS 系統原生的 Big5 解碼引擎！
          decodedContent = await CharsetConverter.decode("Big5", bytes);
        } catch (e) {
          print("⚠️ 檔案 $assetPath 解碼徹底失敗: $e");
          return;
        }
      }

      final List<List<dynamic>> rows = const CsvToListConverter().convert(decodedContent);
      if (rows.length < 2) return;

      // 🌟 自動識別雙層標頭，並將上下兩行合併
      int headerRow1 = -1;
      int headerRow2 = -1;

      for (int i = 0; i < rows.length && i < 8; i++) {
        String rowStr = rows[i].join('').replaceAll(RegExp(r'\s+'), '');
        if (rowStr.contains('廠牌') || rowStr.contains('車型')) {
          headerRow1 = i;
          // 檢查下一行是不是子標題
          if (i + 1 < rows.length) {
            String nextRowStr = rows[i + 1].join('').replaceAll(RegExp(r'\s+'), '');
            if (nextRowStr.contains('型式') || nextRowStr.contains('測試值') || nextRowStr.contains('單位') || nextRowStr.contains('公里')) {
              headerRow2 = i + 1;
            }
          }
          break;
        }
      }

      // 如果連標頭都找不到，直接跳過
      if (headerRow1 == -1) {
        print("⏭️ 找不到標頭，略過檔案: $assetPath");
        return;
      }

      // 黏合上下兩行標頭
      List<String> headers = [];
      int maxCols = rows[headerRow1].length;
      if (headerRow2 != -1 && rows[headerRow2].length > maxCols) maxCols = rows[headerRow2].length;

      for (int col = 0; col < maxCols; col++) {
        String h1 = col < rows[headerRow1].length ? rows[headerRow1][col].toString() : "";
        String h2 = (headerRow2 != -1 && col < rows[headerRow2].length) ? rows[headerRow2][col].toString() : "";

        // 移除所有空白、換行，並替換 Firebase 禁用字元
        String merged = (h1 + h2).replaceAll(RegExp(r'\s+'), '').replaceAll(RegExp(r'[\.\[\]\*/~\(\)（）]'), '_');
        if (merged.isEmpty) merged = "UnknownField_$col";
        headers.add(merged);
      }

      WriteBatch batch = _db.batch();
      int count = 0;
      final CollectionReference vehicleCol = _db.collection('VehicleData');

      // 資料從標頭的「下一行」開始
      int dataStartRow = headerRow2 != -1 ? headerRow2 + 1 : headerRow1 + 1;

      for (int i = dataStartRow; i < rows.length; i++) {
        List<dynamic> row = rows[i];
        if (row.isEmpty || (row.length == 1 && row[0].toString().trim().isEmpty)) continue;

        Map<String, dynamic> dataToUpload = {};
        int limit = row.length < headers.length ? row.length : headers.length;

        for (int j = 0; j < limit; j++) {
          dataToUpload[headers[j]] = row[j];
        }

        // 取得原始廠牌與車型
        String rawBrand = dataToUpload['廠牌']?.toString() ?? '';
        String modelName = (dataToUpload['型號'] ?? dataToUpload['車型'] ?? dataToUpload['車型名稱'] ?? '').toString();

        // 🌟 透過字典將廠牌「正名」
        String cleanBrand = _normalizeBrand(rawBrand, modelName);

        // 如果是 INVALID (例如無資料)，就直接丟棄這行
        if (cleanBrand == 'INVALID') continue;

        dataToUpload['廠牌'] = cleanBrand; // 覆寫回 Map 中
        _allBrands.add(cleanBrand);       // 加入乾淨的索引

        dataToUpload['sourceFile'] = assetPath.split('/').last;
        dataToUpload['uploadTime'] = FieldValue.serverTimestamp();

        batch.set(vehicleCol.doc(), dataToUpload);
        count++;

        if (count >= 500) {
          await batch.commit();
          batch = _db.batch();
          count = 0;
        }
      }

      if (count > 0) await batch.commit();
      print("✅ 成功寫入: ${assetPath.split('/').last}");

    } catch (e) {
      print("❌ 檔案處理失敗 $assetPath: $e");
    }
  }

  // 用來把收集到的廠牌一次存進雲端
  Future<void> _updateBrandIndex() async {
    if (_allBrands.isEmpty) {
      print("⚠️ 沒有收集到任何廠牌，跳過索引更新");
      return;
    }

    try {
      print("📝 正在更新廠牌索引到 Metadata/brand_index...");
      List<String> sortedBrands = _allBrands.toList()..sort();

      await _db.collection('Metadata').doc('brand_index').set({
        'brands': sortedBrands,
        'lastUpdate': FieldValue.serverTimestamp(),
        'totalCount': sortedBrands.length,
      });
      print("✅ 廠牌索引更新成功！共 ${sortedBrands.length} 個廠牌");
    } catch (e) {
      print("❌ 更新廠牌索引失敗: $e");
    }
  }
}