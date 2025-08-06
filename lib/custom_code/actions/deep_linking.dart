// Automatic FlutterFlow imports
import '/flutter_flow/flutter_flow_theme.dart';
import '/flutter_flow/flutter_flow_util.dart';
import 'index.dart'; // Imports other custom actions
import 'package:flutter/material.dart';
// Begin custom action code
// DO NOT REMOVE OR MODIFY THE CODE ABOVE!

// Create a deep linking feature where when clicked, it takes to the current page.
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

Future<String> deepLinking(String url) async {
  try {
    // Get the current route/page context
    String currentPageUrl = url.isNotEmpty ? url : '/home';

    // Create a deep link URL that points to the current page
    String deepLinkUrl = 'https://yourapp.com$currentPageUrl';

    // Alternative: Create a custom scheme deep link
    // String deepLinkUrl = 'yourapp://navigate$currentPageUrl';

    // Copy the deep link to clipboard for easy sharing
    await Clipboard.setData(ClipboardData(text: deepLinkUrl));

    // Optionally share the deep link
    await Share.share(
      deepLinkUrl,
      subject: 'Check out this page!',
    );

    return deepLinkUrl;
  } catch (e) {
    // Handle any errors that might occur during deep link generation
    print('Error generating deep link: $e');
    return '';
  }
}
