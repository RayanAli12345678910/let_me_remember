import 'package:flutter/material.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import '../services/purchase_service.dart';
import '../theme.dart';
import '../widgets/logo.dart';

class PaywallScreen extends StatefulWidget {
  const PaywallScreen({super.key});

  @override
  State<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends State<PaywallScreen> {
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    // In a real app, you would listen to purchase updates here.
    // For this boilerplate, we'll just let the service handle it.
    _loading = false;
  }

  void _buySubscription() async {
    setState(() => _loading = true);
    final success = await PurchaseService.instance.buySubscription();
    if (!mounted) return;
    setState(() => _loading = false);

    if (success) {
      Navigator.of(context).pop(true); // Return true to indicate success
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Purchase failed or cancelled.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(false),
        ),
        title: const Text('Unlock Unlimited'),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: SafeArea(
        child: Column(
          children: [
            const Spacer(),
            const AppLogo(size: 80),
            const SizedBox(height: 24),
            const Text(
              'You\'ve used your 3 free reminders.',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -0.5),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                'One forgotten auto-renewal can cost you much more than this. Keep unlimited reminders and never miss a date again.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, color: Colors.black.withValues(alpha: 0.6), height: 1.5),
              ),
            ),
            const SizedBox(height: 40),

            // Features list
            _buildFeatureRow(Icons.check_circle, 'Unlimited reminders'),
            _buildFeatureRow(Icons.check_circle, '72-hour advance warnings'),
            _buildFeatureRow(Icons.check_circle, 'No hidden fees'),

            const Spacer(),

            // Price & Button
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const Text(
                    '\$9.99 / year',
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Less than \$1 a month',
                    style: TextStyle(fontSize: 14, color: Colors.black.withValues(alpha: 0.5)),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    height: 64,
                    child: FilledButton(
                      onPressed: _loading ? null : _buySubscription,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        foregroundColor: Colors.white,
                      ),
                      child: _loading
                          ? const CircularProgressIndicator(color: Colors.white)
                          : const Text('Start Saving Now'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('Maybe later', style: TextStyle(color: Colors.black54)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeatureRow(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 8),
      child: Row(
        children: [
          Icon(icon, color: AppTheme.success, size: 24),
          const SizedBox(width: 12),
          Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}