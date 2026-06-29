import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart'; //引入 Auth
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'pages/main_shell.dart';
import 'pages/home_page.dart';
import 'pages/login_page.dart';
import 'pages/verification_pending_page.dart';
import 'services/fuel_price_service.dart';

void main() async {
  // 1. 確保基礎插件初始化
  WidgetsFlutterBinding.ensureInitialized();

  // 2. 載入燃油/電費設定
  await FuelPriceService.init();

  // 3. 直接啟動 App（ProviderScope 讓 Riverpod provider 在整個 widget tree 可用）
  runApp(const ProviderScope(child: CarbonNavigationApp()));

  // 4. 背景執行 Firebase 初始化
  _initFirebase();
}

Future<void> _initFirebase() async {
  try {
    if (Firebase.apps.isEmpty) {
      // 讀取 android/app/google-services.json（已加入 .gitignore，不含明文金鑰）
      await Firebase.initializeApp();
    }
  } catch (e) {
    debugPrint("Firebase 初始化失敗: $e");
  }
}

class CarbonNavigationApp extends StatelessWidget {
  const CarbonNavigationApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Carbon Navigation App',
      routes: {
        '/vehicle': (context) => const HomePage(),
      },
      // 使用 FutureBuilder 先確認 Firebase 是否準備好
      home: FutureBuilder(
        future: Firebase.apps.isEmpty ? _initFirebase() : Future.value(),
        builder: (context, firebaseSnapshot) {
          // 如果 Firebase 還在載入，顯示轉圈圈
          if (firebaseSnapshot.connectionState == ConnectionState.waiting) {
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          }

          // Firebase 準備好後，才開始監聽登入狀態
          // 使用 userChanges() 而非 authStateChanges()，
          // 可偵測 user.reload() 後 emailVerified 的變化
          return StreamBuilder<User?>(
            stream: FirebaseAuth.instance.userChanges(),
            builder: (context, authSnapshot) {
              if (authSnapshot.connectionState == ConnectionState.waiting) {
                return const Scaffold(body: Center(child: CircularProgressIndicator()));
              }
              final user = authSnapshot.data;
              if (user != null) {
                // 已登入但 Email 尚未驗證 -> 驗證待完成頁
                if (!user.emailVerified) {
                  return VerificationPendingPage(email: user.email ?? '');
                }
                // 已登入且已驗證 -> 主頁面
                return const MainShell();
              }
              // 未登入 -> 登入頁
              return const LoginPage();
            },
          );
        },
      ),
    );
  }
}