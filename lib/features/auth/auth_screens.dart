import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skaldfold/core/auth/auth_service.dart';
import 'package:skaldfold/core/auth/google_web_button_stub.dart'
    if (dart.library.js_interop) 'package:skaldfold/core/auth/google_web_button_web.dart';
import 'package:skaldfold/core/theme/panel_pop_theme.dart';
import 'package:skaldfold/core/widgets/skaldfold_logo.dart';
import 'package:skaldfold/core/widgets/stitch_ui.dart';

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _userController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(authControllerProvider.notifier).ensureGoogleInitialized();
      });
    }
  }

  @override
  void dispose() {
    _userController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _runAuth(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on AuthException catch (e) {
      if (mounted) {
        setState(() => _error = e.message);
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isTablet =
        MediaQuery.sizeOf(context).width >= PanelPopTheme.tabletBreakpoint;
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.72);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints:
                BoxConstraints(maxWidth: isTablet ? 480 : double.infinity),
            child: ListView(
              padding: EdgeInsets.symmetric(
                horizontal: isTablet ? 28 : 20,
                vertical: 16,
              ),
              children: [
                const Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    SkaldfoldLogo(size: 30),
                    StitchBadgePill(label: 'ISSUE #01', highlighted: true),
                  ],
                ),
                const SizedBox(height: 44),
                Text(
                  'WELCOME BACK TO SKALDFOLD',
                  style: PanelPopTheme.display(isTablet ? 40 : 34),
                ),
                const SizedBox(height: 8),
                Text(
                  'Sign in to sync your comic library, reading lists, and page progress.',
                  style: TextStyle(fontSize: 14, color: muted, height: 1.4),
                ),
                const SizedBox(height: 24),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Username',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _userController,
                          enabled: !_busy,
                          decoration:
                              const InputDecoration(hintText: 'alex_mercer'),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Password',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: _passwordController,
                          enabled: !_busy,
                          obscureText: true,
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.lock_outline, size: 18),
                            hintText: '••••••••••',
                          ),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _error!,
                            style: TextStyle(
                              fontSize: 13,
                              color: Theme.of(context).colorScheme.error,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        StitchPrimaryButton(
                          label: 'Sign In',
                          busy: _busy,
                          onPressed: () => _runAuth(
                            () => ref
                                .read(authControllerProvider.notifier)
                                .signInLocal(
                                  username: _userController.text,
                                  password: _passwordController.text,
                                ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            const Expanded(child: Divider()),
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12),
                              child: Text(
                                'OR CONTINUE WITH',
                                style: PanelPopTheme.mono(
                                  10,
                                  color: muted,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const Expanded(child: Divider()),
                          ],
                        ),
                        const SizedBox(height: 16),
                        if (kIsWeb)
                          Center(
                            child: buildGoogleWebSignInButton() ??
                                const SizedBox.shrink(),
                          )
                        else
                          StitchOutlinedButton(
                            icon: Icons.mail_outline,
                            label: 'Login with Gmail',
                            onPressed: _busy
                                ? null
                                : () => _runAuth(
                                      () => ref
                                          .read(authControllerProvider.notifier)
                                          .signInWithGoogle(),
                                    ),
                          ),
                        const SizedBox(height: 10),
                        StitchOutlinedButton(
                          icon: Icons.phone_iphone,
                          label: 'Login with Apple',
                          onPressed: _busy
                              ? null
                              : () => setState(
                                    () => _error =
                                        'Sign in with Apple requires iOS/iPadOS with a paid Apple Developer membership.',
                                  ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'New to Skaldfold? ',
                      style: TextStyle(color: muted, fontSize: 13),
                    ),
                    GestureDetector(
                      onTap: _busy ? null : () => context.push('/signup'),
                      child: Text(
                        'Create an account',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SignUpScreen extends ConsumerStatefulWidget {
  const SignUpScreen({super.key});

  @override
  ConsumerState<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends ConsumerState<SignUpScreen> {
  final _userController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(authControllerProvider.notifier).ensureGoogleInitialized();
      });
    }
  }

  @override
  void dispose() {
    _userController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authControllerProvider.notifier).signUpLocal(
            username: _userController.text,
            password: _passwordController.text,
          );
    } on AuthException catch (e) {
      if (mounted) {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isTablet =
        MediaQuery.sizeOf(context).width >= PanelPopTheme.tabletBreakpoint;

    return Scaffold(
      appBar: AppBar(
        leading: StitchBackButton(
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/signin'),
        ),
        title: const SkaldfoldLogo(size: 28),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints:
              BoxConstraints(maxWidth: isTablet ? 480 : double.infinity),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const SizedBox(height: 16),
              Text(
                'CREATE ACCOUNT',
                style: PanelPopTheme.display(isTablet ? 40 : 34),
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Username',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _userController,
                        enabled: !_busy,
                        decoration:
                            const InputDecoration(hintText: 'skald_reader'),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Password',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: _passwordController,
                        enabled: !_busy,
                        obscureText: true,
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.lock_outline, size: 18),
                          hintText: 'At least 4 characters',
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      StitchPrimaryButton(
                        label: 'Sign Up',
                        busy: _busy,
                        onPressed: _submit,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
