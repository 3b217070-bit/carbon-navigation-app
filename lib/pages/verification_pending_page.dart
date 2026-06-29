import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

class VerificationPendingPage extends StatefulWidget {
  final String email;
  const VerificationPendingPage({super.key, required this.email});

  @override
  State<VerificationPendingPage> createState() => _VerificationPendingPageState();
}

class _VerificationPendingPageState extends State<VerificationPendingPage> {
  bool _isSending = false;
  bool _isChecking = false;
  String? _feedbackMessage;
  bool _feedbackIsError = false;

  Future<void> _resend() async {
    setState(() { _isSending = true; _feedbackMessage = null; });
    try {
      await FirebaseAuth.instance.currentUser!.sendEmailVerification();
      _showFeedback('驗證信已重新寄出，請至信箱點擊連結', isError: false);
    } on FirebaseAuthException catch (e) {
      final msg = e.code == 'too-many-requests'
          ? '寄送過於頻繁，請稍後再試'
          : '寄送失敗：${e.message}';
      _showFeedback(msg, isError: true);
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  Future<void> _checkVerified() async {
    setState(() { _isChecking = true; _feedbackMessage = null; });
    try {
      await FirebaseAuth.instance.currentUser!.reload();
      final verified = FirebaseAuth.instance.currentUser?.emailVerified ?? false;
      if (!verified) {
        _showFeedback('尚未完成驗證，請至信箱點擊驗證連結後再試', isError: true);
      }
      // 若已驗證，main.dart 的 userChanges() 會自動 emit，切換到 MainShell
    } catch (_) {
      _showFeedback('無法確認狀態，請稍後再試', isError: true);
    } finally {
      if (mounted) setState(() => _isChecking = false);
    }
  }

  void _showFeedback(String msg, {required bool isError}) {
    if (mounted) {
      setState(() {
        _feedbackMessage = msg;
        _feedbackIsError = isError;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isBusy = _isSending || _isChecking;

    return Scaffold(
      backgroundColor: Colors.grey[100],
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.mark_email_unread_outlined, size: 80, color: Colors.orange),
              const SizedBox(height: 24),
              const Text(
                '請驗證您的電子郵件',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Text(
                '驗證信已寄至\n${widget.email}',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, color: Colors.grey[700]),
              ),
              const SizedBox(height: 8),
              Text(
                '請至信箱點擊驗證連結，完成後回到此頁按「已完成驗證」繼續。',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: Colors.grey[500]),
              ),
              if (_feedbackMessage != null) ...[
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: (_feedbackIsError ? Colors.red : Colors.green).withAlpha(20),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: (_feedbackIsError ? Colors.red : Colors.green).withAlpha(80),
                    ),
                  ),
                  child: Text(
                    _feedbackMessage!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _feedbackIsError ? Colors.red[700] : Colors.green[700],
                      fontSize: 14,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 32),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton.icon(
                  icon: _isChecking
                      ? const SizedBox(
                          width: 18, height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.check_circle_outline),
                  label: const Text('已完成驗證，繼續', style: TextStyle(fontSize: 16)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: Colors.green.withAlpha(100),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: isBusy ? null : _checkVerified,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: OutlinedButton.icon(
                  icon: _isSending
                      ? const SizedBox(
                          width: 18, height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send_outlined),
                  label: const Text('重新寄送驗證信', style: TextStyle(fontSize: 16)),
                  onPressed: isBusy ? null : _resend,
                ),
              ),
              const SizedBox(height: 20),
              TextButton.icon(
                icon: const Icon(Icons.logout, size: 18, color: Colors.grey),
                label: const Text('登出，使用其他帳號', style: TextStyle(color: Colors.grey)),
                onPressed: isBusy ? null : () => FirebaseAuth.instance.signOut(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
