"""
車輛資料轉換工具：xlsx → JSON
用法：
  python convert_xlsx_to_json.py <xlsx檔案路徑> [car|motorcycle]

範例：
  python convert_xlsx_to_json.py 新車輛資料.xlsx car
  python convert_xlsx_to_json.py 機車資料.xlsx motorcycle
  python convert_xlsx_to_json.py 全部資料.xlsx  ← 自動判斷分類

輸出：
  ../assets/car.json  或  ../assets/motorcycle.json
"""

import sys
import json
import math
import os

try:
    import openpyxl
except ImportError:
    print("❌ 請先安裝 openpyxl：pip install openpyxl")
    sys.exit(1)


# ── 欄位對應表（左=xlsx中可能出現的名稱，右=JSON輸出欄位名稱）
CAR_COLUMN_MAP = {
    # 廠牌
    "brand": "Brand",
    "廠牌": "Brand",
    "品牌": "Brand",
    # 車型
    "model name": "Model Name",
    "model": "Model Name",
    "型號": "Model Name",
    "車型": "Model Name",
    # 排氣量
    "exhaust volume (c.c.)": "Exhaust volume (c.c.)",
    "exhaust volume": "Exhaust volume (c.c.)",
    "排氣量": "Exhaust volume (c.c.)",
    "cc": "Exhaust volume (c.c.)",
    # 油耗（燃油）
    "average fuel consumption (km/l)": "Average fuel consumption (km/L)",
    "average fuel consumption": "Average fuel consumption (km/L)",
    "油耗": "Average fuel consumption (km/L)",
    "燃油效率": "Average fuel consumption (km/L)",
    "fuel consumption (km/l)": "Average fuel consumption (km/L)",
    # 電耗（電動）
    "average fuel consumption (km/kwh)": "Average fuel consumption (km/kWh)",
    "電耗": "Average fuel consumption (km/kWh)",
    "electric consumption": "Average fuel consumption (km/kWh)",
    "fuel consumption (km/kwh)": "Average fuel consumption (km/kWh)",
    # 電動續航
    "electric range (km)": "Electric range (km)",
    "純電續航": "Electric range (km)",
    "electric range": "Electric range (km)",
    # 燃料類型
    "fuel type": "Fuel Type",
    "燃料類型": "Fuel Type",
    "燃料": "Fuel Type",
    # 年份
    "year": "Year",
    "年份": "Year",
    "年式": "Year",
}

MOTORCYCLE_COLUMN_MAP = {
    "brand": "Brand",
    "廠牌": "Brand",
    "品牌": "Brand",
    "model name": "Model Name",
    "model": "Model Name",
    "型號": "Model Name",
    "車型": "Model Name",
    "exhaust volume (c.c.)": "Exhaust volume (c.c.)",
    "exhaust volume": "Exhaust volume (c.c.)",
    "排氣量": "Exhaust volume (c.c.)",
    "cc": "Exhaust volume (c.c.)",
    "average fuel consumption (km/l)": "Average fuel consumption (km/L)",
    "average fuel consumption": "Average fuel consumption (km/L)",
    "油耗": "Average fuel consumption (km/L)",
    "average fuel consumption (km/kwh)": "Average fuel consumption (km/kWh)",
    "電耗": "Average fuel consumption (km/kWh)",
    "fuel type": "Fuel Type",
    "燃料類型": "Fuel Type",
    "year": "Year",
    "年份": "Year",
    "年式": "Year",
}


def clean_value(v):
    """把 None / NaN / 空字串統一處理"""
    if v is None:
        return None
    if isinstance(v, float) and math.isnan(v):
        return None
    if isinstance(v, str) and v.strip() == "":
        return None
    return v


def map_row(row: dict, column_map: dict, vehicle_type: str) -> dict:
    """把原始列資料對應到 JSON 欄位"""
    result = {}
    for raw_key, raw_val in row.items():
        if raw_key is None:
            continue
        normalized = str(raw_key).strip().lower()
        mapped_key = column_map.get(normalized)
        if mapped_key:
            result[mapped_key] = clean_value(raw_val)
        else:
            # 不在對應表的欄位原樣保留（不丟棄）
            result[str(raw_key).strip()] = clean_value(raw_val)

    # 汽車固定加 type 欄位
    if vehicle_type == "car":
        result.setdefault("type", "CAR")
        result.setdefault("Fuel Type", "汽油")

    return result


def guess_type_from_row(row: dict) -> str:
    """根據資料內容猜測是機車還是汽車"""
    cc_val = None
    for k, v in row.items():
        if k and "exhaust" in str(k).lower() or "排氣量" in str(k) or str(k).lower() == "cc":
            cc_val = v
            break
    if cc_val is not None:
        try:
            cc = float(cc_val)
            return "motorcycle" if cc <= 1000 else "car"
        except (TypeError, ValueError):
            pass
    # 有 Fuel Type 欄位通常是汽車
    for k in row:
        if k and "fuel type" in str(k).lower():
            return "car"
    return "car"


def read_xlsx(path: str):
    wb = openpyxl.load_workbook(path, data_only=True)
    sheets = wb.sheetnames
    print(f"📄 找到 {len(sheets)} 個工作表：{sheets}")
    all_data = {}
    for sheet_name in sheets:
        ws = wb[sheet_name]
        rows = list(ws.iter_rows(values_only=True))
        if len(rows) < 2:
            print(f"  ⚠️  工作表「{sheet_name}」資料不足，跳過")
            continue
        headers = [str(h).strip() if h is not None else None for h in rows[0]]
        data = []
        for row in rows[1:]:
            if all(v is None for v in row):
                continue
            data.append(dict(zip(headers, row)))
        print(f"  ✅ 工作表「{sheet_name}」：{len(data)} 筆資料")
        all_data[sheet_name] = data
    return all_data


def convert(xlsx_path: str, vehicle_type: str | None):
    if not os.path.exists(xlsx_path):
        print(f"❌ 找不到檔案：{xlsx_path}")
        sys.exit(1)

    all_sheets = read_xlsx(xlsx_path)
    if not all_sheets:
        print("❌ 沒有讀到任何資料")
        sys.exit(1)

    # 全部 sheet 合併
    all_rows = []
    for rows in all_sheets.values():
        all_rows.extend(rows)

    print(f"\n📊 共 {len(all_rows)} 筆原始資料")

    # 判斷車種
    if vehicle_type is None:
        vehicle_type = guess_type_from_row(all_rows[0])
        print(f"🔍 自動判斷為：{vehicle_type}")

    column_map = CAR_COLUMN_MAP if vehicle_type == "car" else MOTORCYCLE_COLUMN_MAP
    out_filename = "car.json" if vehicle_type == "car" else "motorcycle.json"
    out_path = os.path.join(os.path.dirname(__file__), "..", "assets", out_filename)

    converted = []
    skipped = 0
    for row in all_rows:
        mapped = map_row(row, column_map, vehicle_type)
        # 至少要有 Brand 或 Model Name 才保留
        if not mapped.get("Brand") and not mapped.get("Model Name"):
            skipped += 1
            continue
        converted.append(mapped)

    print(f"✅ 轉換完成：{len(converted)} 筆（跳過空白列 {skipped} 筆）")
    print(f"💾 輸出到：{os.path.abspath(out_path)}")

    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(converted, f, ensure_ascii=False, indent=4)

    print("\n🎉 完成！請重新執行 flutter run 讓 App 載入新資料。")
    print("\n前三筆輸出範例：")
    for item in converted[:3]:
        print(json.dumps(item, ensure_ascii=False))


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(0)

    xlsx_file = sys.argv[1]
    vtype = sys.argv[2].lower() if len(sys.argv) >= 3 else None
    if vtype and vtype not in ("car", "motorcycle"):
        print("❌ 第二個參數只能是 car 或 motorcycle")
        sys.exit(1)

    convert(xlsx_file, vtype)
