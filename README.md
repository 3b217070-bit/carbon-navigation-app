<img width="1080" height="2400" alt="map" src="https://github.com/user-attachments/assets/6920659c-0be2-4cf9-b72b-e8fa09a91648" /># 綠途智選：低碳智慧出行導航 App

> 結合導航與碳足跡管理的跨平台行動應用程式
> 國立勤益科技大學 資訊工程系 學生實務專題

一款協助使用者「在出行時看見並選擇最低碳交通方式與路線」的 Android App。
有別於一般導航只提供最快／最短路線，本系統導入交通部官方車輛能效資料，
依使用者**實際車款**精準計算碳排，並將每次減碳成果累積為「個人減碳存摺」。

---

## ✨ 主要特色

| 特色 | 說明 |
|------|------|
| 🔬 **細分車款碳排計算** | 導入交通部 106–115 年能效資料（小客車 1,564 筆＋機車 1,537 筆），依實際車款而非籠統分類計算碳排 |
| 🗺️ **三種智慧路線** | 最快 / 最短 / **最減碳**（含壅塞懲罰，在多條候選路線中選總碳排最低） |
| 🌱 **個人減碳存摺** | 紀錄、週報、月報三面向分析，並將節省碳排換算成「種樹數」 |
| 🚗 **購車碳排比較器** | 最多同時比較 6 台車的全年碳排，輔助購車決策 |
| ✅ **返回確認機制** | 跳轉外部 Google Maps 導航後，以對話框等待使用者確認抵達才寫入紀錄，無需背景定位權限 |

---

## 📱 螢幕截圖

| 路線與碳排 | 減碳存摺 | 購車比較 |
|:---:|:---:|:---:|
| <img width="1080" height="2400" alt="map" src="https://github.com/user-attachments/assets/6bc7e37a-975c-4e35-8232-557e73026eee" /> | <img width="1080" height="2400" alt="passbook" src="https://github.com/user-attachments/assets/dbd0a519-1711-4836-b0f7-702d150bde3c" /> | <img width="1080" height="2400" alt="compare" src="https://github.com/user-attachments/assets/c51d312c-6cc7-407f-b780-39f36ef44ad0" /> |

> 截圖待補。可在 GitHub 網頁編輯 README 時直接拖曳圖片上傳，或將圖片放入 `screenshots/` 資料夾。

---

## 🛠️ 技術棧

- **前端框架**：Flutter (Dart)
- **狀態管理**：Riverpod
- **後端服務**：Firebase（Authentication + Cloud Firestore）
- **地圖服務**：Google Maps Platform（Maps / Places / Directions API）
- **外部導航**：url_launcher（Deep Linking）
- **本地資料**：car.json / motorcycle.json（隨 App 打包，離線可用）

---

## 📐 系統架構

```
┌─ 用戶端 (Flutter App) ──────────┐     ┌─ 雲端服務層 ──────────────┐
│  導航介面 / 減碳存摺 / 購車比較   │     │  Google Maps Platform     │
│  碳排計算引擎（本地運算）         │◄───►│  Directions / Places API  │
│  本地靜態資料 car/motorcycle.json│     │  Firebase（Auth+Firestore）│
└─────────────────────────────────┘     └───────────────────────────┘
```

碳排公式：`碳排(g) = 距離(km) ÷ 能效 × 排放係數`
- 汽油：2,263.1 g CO₂/L　|　電網：474 g CO₂e/kWh（台電 113 年度）

---

## 🚀 安裝與執行

### 環境需求
- Flutter SDK（Dart `^3.11.0`）
- Android Studio / Android SDK

### 步驟

1. Clone 專案
   ```bash
   git clone https://github.com/3b217070-bit/carbon-navigation-app.git
   cd carbon-navigation-app
   ```

2. 安裝套件
   ```bash
   flutter pub get
   ```

3. 設定金鑰（**必要**，否則地圖無法運作）
   - 複製 `lib/config/secrets.dart.example` 為 `lib/config/secrets.dart`，填入 Google Maps API 金鑰
   - 將 Firebase 的 `google-services.json` 放入 `android/app/`

4. 執行
   ```bash
   flutter run
   ```

> ⚠️ `secrets.dart` 與 `google-services.json` 含機密金鑰，已列入 `.gitignore` 不會上傳。

---

## 🧪 測試

```bash
flutter test
```
涵蓋碳排計算、排放係數與購車比較服務的單元測試。

---

## 👥 團隊成員

- 陳緯帆
- 林柏翰

**指導教授**：林俊榮　|　**單位**：國立勤益科技大學 資訊工程系

---

## 📄 資料來源

- 交通部公路局「車型耗能證明」核發資料（106–115 年）
- 行政院環境部溫室氣體排放係數管理表（2024）
- 台灣電力公司 113 年度電力排碳係數
