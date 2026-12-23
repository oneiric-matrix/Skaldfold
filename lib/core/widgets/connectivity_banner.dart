import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skaldfold/core/state/library_providers.dart';
import 'package:skaldfold/core/theme/panel_pop_theme.dart';
import 'package:skaldfold/core/widgets/connectivity_stub.dart'
    if (dart.library.js_interop) 'package:skaldfold/core/widgets/connectivity_web.dart'
    as conn;

/// Displays a subtle non-intrusive top strip whenever the device loses
/// internet connectivity. Switches immediately between online and offline modes
/// without ever navigating away from the current page or interrupting reading.
class ConnectivityBanner extends ConsumerStatefulWidget {
  const ConnectivityBanner({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<ConnectivityBanner> createState() => _ConnectivityBannerState();
}

class _ConnectivityBannerState extends ConsumerState<ConnectivityBanner> {
  late bool _isOnline;

  @override
  void initState() {
    super.initState();
    _isOnline = conn.isBrowserOnline();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(isOnlineProvider.notifier).state = _isOnline;
      }
    });
    conn.subscribeBrowserConnectivity((online) {
      if (mounted && _isOnline != online) {
        setState(() => _isOnline = online);
        ref.read(isOnlineProvider.notifier).state = online;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (!_isOnline)
          Material(
            color: PanelPopTheme.tangerinePop,
            child: SafeArea(
              bottom: false,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 5,
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.wifi_off, size: 14, color: Colors.black87),
                    SizedBox(width: 6),
                    Text(
                      'No Internet Connection · Offline Mode',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Colors.black87,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        Expanded(child: widget.child),
      ],
    );
  }
}
