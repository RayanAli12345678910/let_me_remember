import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PurchaseService {
  static final PurchaseService instance = PurchaseService._init();

  // Replace this with the actual product ID you create in the Google Play Console
  static const String productId = 'premium_yearly_999';

  PurchaseService._init();

  /// Checks if the user has hit the 3 free reminder limit
  Future<bool> checkLimitReached() async {
    final prefs = await SharedPreferences.getInstance();
    final isPro = prefs.getBool('isPro') ?? false;
    if (isPro) return false; // No limit

    final count = prefs.getInt('reminderCount') ?? 0;
    return count >= 3;
  }

  /// Increments the reminder count (called when a reminder is confirmed)
  Future<void> incrementReminderCount() async {
    final prefs = await SharedPreferences.getInstance();
    final count = prefs.getInt('reminderCount') ?? 0;
    await prefs.setInt('reminderCount', count + 1);
  }

  /// Triggers the Google Play Billing flow
  Future<bool> buySubscription() async {
    final isAvailable = await InAppPurchase.instance.isAvailable();
    if (!isAvailable) return false;

    final response = await InAppPurchase.instance.queryProductDetails({productId});
    if (response.productDetails.isEmpty) {
      // In a real app, this means the product ID is wrong or not setup in Play Console
      return false;
    }

    final purchaseParam = PurchaseParam(productDetails: response.productDetails.first);
    // For auto-renewing subscriptions, use buyNonConsumable
    final success = await InAppPurchase.instance.buyNonConsumable(purchaseParam: purchaseParam);

    if (success) {
      // NOTE: In a production app, you must listen to purchaseStream to verify the receipt!
      // For this boilerplate, we assume success and save locally.
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('isPro', true);
      return true;
    }
    return false;
  }
}