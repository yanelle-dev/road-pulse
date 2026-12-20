import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../achievement_service.dart';
import '../api_service.dart';
import '../app_theme.dart';
import '../constants.dart';
import '../fresh_prefs.dart';
import '../notification_service.dart';
import '../recording_settings.dart';
import '../widgets/theme_mode_selector.dart';
import 'auth_screen.dart';

class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  Map<String, dynamic> _profile = {
    'phone': '',
    'name': 'Водитель',
    'city': 'Москва',
    'car_clearance': 0,
    'car_model': '',
    'car_tires': '',
  };

  String _appVersionString = 'Дорожный пульс';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadProfile();
    _loadAppVersion();
  }

  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) {
        setState(() {
          _appVersionString =
              'Дорожный пульс ${info.version} · сборка ${info.buildNumber}';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _appVersionString = 'Дорожный пульс';
        });
      }
    }
  }

  Future<void> _loadProfile() async {
    final p = await ApiService.getUserProfile();
    final prefs = await freshPrefs();
    p['car_model'] = prefs.getString('auth_car_model') ?? '';
    p['car_tires'] = prefs.getString('auth_car_tires') ?? '';
    if (mounted) {
      setState(() => _profile = p);
    }
  }

  Future<void> _showEditProfileDialog(PolotnoColors colors) async {
    final nameCtrl = TextEditingController(text: _profile['name']);
    final cityCtrl = TextEditingController(text: _profile['city']);
    final currentClearance = _profile['car_clearance'];
    final clearanceCtrl = TextEditingController(
      text: (currentClearance is int && currentClearance > 0)
          ? currentClearance.toString()
          : '',
    );
    final modelCtrl = TextEditingController(text: _profile['car_model'] ?? '');
    final tiresCtrl = TextEditingController(text: _profile['car_tires'] ?? '');

    try {
      await showDialog(
        context: context,
        builder: (ctx) {
          return AlertDialog(
            backgroundColor: colors.surf,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: Text(
              "Редактировать данные",
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 18,
                color: colors.ink,
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    style: TextStyle(
                      fontFamily: AppTheme.fontUi,
                      color: colors.ink,
                    ),
                    decoration: InputDecoration(
                      labelText: "Имя (ФИО)*",
                      labelStyle: TextStyle(color: colors.ink3),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: cityCtrl,
                    style: TextStyle(
                      fontFamily: AppTheme.fontUi,
                      color: colors.ink,
                    ),
                    decoration: InputDecoration(
                      labelText: "Город*",
                      labelStyle: TextStyle(color: colors.ink3),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: modelCtrl,
                    style: TextStyle(
                      fontFamily: AppTheme.fontUi,
                      color: colors.ink,
                    ),
                    decoration: InputDecoration(
                      labelText: "Марка и модель авто",
                      labelStyle: TextStyle(color: colors.ink3),
                      hintText: "Например, Skoda Octavia",
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: tiresCtrl,
                    style: TextStyle(
                      fontFamily: AppTheme.fontUi,
                      color: colors.ink,
                    ),
                    decoration: InputDecoration(
                      labelText: "Параметры шин",
                      labelStyle: TextStyle(color: colors.ink3),
                      hintText: "Например, 205/55 R16",
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: clearanceCtrl,
                    keyboardType: TextInputType.number,
                    style: TextStyle(
                      fontFamily: AppTheme.fontUi,
                      color: colors.ink,
                    ),
                    decoration: InputDecoration(
                      labelText: "Клиренс (мм), не обязательно",
                      labelStyle: TextStyle(color: colors.ink3),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text("Отмена", style: TextStyle(color: colors.ink3)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.mark,
                  foregroundColor: colors.onMark,
                  elevation: 0,
                ),
                onPressed: () async {
                  final name = nameCtrl.text.trim();
                  final city = cityCtrl.text.trim();
                  if (name.isEmpty || city.isEmpty) {
                    return;
                  }
                  final clearance = int.tryParse(clearanceCtrl.text.trim()) ?? 0;
                  final model = modelCtrl.text.trim();
                  final tires = tiresCtrl.text.trim();

                  final prefs = await freshPrefs();
                  await prefs.setString('auth_car_model', model);
                  await prefs.setString('auth_car_tires', tires);

                  await AchievementService.checkCarProfile(
                    model: model,
                    tires: tires,
                    clearance: clearance,
                  );

                  await ApiService.updateProfile(
                    name: name,
                    city: city,
                    clearance: clearance,
                  );
                  if (mounted) {
                    _loadProfile();
                  }
                  if (ctx.mounted) {
                    Navigator.pop(ctx);
                  }
                },
                child: const Text("Сохранить"),
              ),
            ],
          );
        },
      );
    } finally {
      nameCtrl.dispose();
      cityCtrl.dispose();
      clearanceCtrl.dispose();
      modelCtrl.dispose();
      tiresCtrl.dispose();
    }
  }

  Future<void> _showChangePhoneSheet(PolotnoColors colors) async {
    final currentPhone = _profile['phone']?.toString() ?? '';
    final updatedPhone = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surf,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _ChangePhoneSheet(currentPhone: currentPhone),
    );
    if (updatedPhone != null && mounted) {
      setState(() => _profile = {..._profile, 'phone': updatedPhone});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Номер телефона обновлён: $updatedPhone")),
      );
    }
  }

  Future<void> _showThresholdSheet(PolotnoColors colors) async {
    final saved = await showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surf,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _RecordThresholdSheet(
        initialSpeed: minRecordSpeedNotifier.value,
      ),
    );
    if (saved != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Порог записи сохранён: ${saved.round()} км/ч")),
      );
    }
  }

  Future<void> _handleLogout() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ApiService.logout();
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        polotnoRoute(const AuthScreen()),
        (route) => false,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleDeleteAccount(PolotnoColors colors) async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: colors.surf,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(
            "Удалить аккаунт?",
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 18,
              color: colors.ink,
            ),
          ),
          content: Text(
            "Ваш профиль и номер телефона будут безвозвратно удалены. Записанные дефекты полотна останутся на карте анонимно.",
            style: TextStyle(
              fontFamily: AppTheme.fontUi,
              fontSize: 13.5,
              color: colors.ink2,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text("Отмена", style: TextStyle(color: colors.ink3)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.s3,
                foregroundColor: Colors.white,
                elevation: 0,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text("Удалить"),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final success = await ApiService.deleteAccount();
      if (!mounted) return;
      if (success) {
        Navigator.pushAndRemoveUntil(
          context,
          polotnoRoute(const AuthScreen()),
          (route) => false,
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Не удалось удалить аккаунт на сервере")),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    final phone = _profile['phone']?.toString() ?? '';
    final clearanceVal = _profile['car_clearance'];
    final clearanceStr = (clearanceVal is int && clearanceVal > 0)
        ? "клиренс $clearanceVal мм"
        : "клиренс не указан";
    final carModel = _profile['car_model'] as String? ?? '';
    final carSubtitle = carModel.isNotEmpty
        ? "${_profile['city']} · $carModel · $clearanceStr"
        : "${_profile['city']} · $clearanceStr";

    return Scaffold(
      backgroundColor: colors.voidBg,
      body: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                onTap: () => Navigator.pop(context),
                borderRadius: BorderRadius.circular(13),
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: colors.surf,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: colors.edge2),
                  ),
                  child: Icon(
                    Icons.arrow_back_rounded,
                    color: colors.ink,
                    size: 18,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 22),
            Text(
              "Аккаунт",
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 30,
                fontWeight: FontWeight.w700,
                color: colors.ink,
                letterSpacing: -0.8,
              ),
            ),
            _buildSectionHeader("ВХОД", colors),
            _buildGroupCard(
              colors: colors,
              children: [
                _buildRowItem(
                  colors: colors,
                  icon: Icons.phone_android_rounded,
                  title: phone.isNotEmpty ? phone : 'Номер не указан',
                  subtitle: "Нажмите, чтобы изменить с кодом",
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    color: colors.ink3,
                    size: 20,
                  ),
                  onTap: () => _showChangePhoneSheet(colors),
                ),
                _buildRowItem(
                  colors: colors,
                  icon: Icons.person_outline_rounded,
                  title: _profile['name'] ?? 'Водитель',
                  subtitle: carSubtitle,
                  trailing: Icon(
                    Icons.edit_outlined,
                    color: colors.markInk,
                    size: 18,
                  ),
                  onTap: () => _showEditProfileDialog(colors),
                ),
              ],
            ),
            _buildSectionHeader("ВНЕШНИЙ ВИД", colors),
            const ThemeModeSelector(),
            _buildSectionHeader("ЗАПИСЬ", colors),
            _buildGroupCard(
              colors: colors,
              children: [
                _buildRowItem(
                  colors: colors,
                  icon: Icons.location_on_outlined,
                  title: "Геопозиция в фоне",
                  subtitle: "Разрешена",
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: colors.s1Soft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      "ВКЛ",
                      style: TextStyle(
                        fontFamily: AppTheme.fontUi,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: colors.s1,
                      ),
                    ),
                  ),
                ),
                ValueListenableBuilder<double>(
                  valueListenable: minRecordSpeedNotifier,
                  builder: (context, minSpeed, _) {
                    final label = minSpeed.round();
                    final note = label <= kMinDefectSpeedKmh.round()
                        ? 'рекомендованный'
                        : 'пользовательский';
                    return _buildRowItem(
                      colors: colors,
                      icon: Icons.speed_rounded,
                      title: "Порог записи",
                      subtitle: "$label км/ч · $note",
                      trailing: Icon(
                        Icons.chevron_right_rounded,
                        color: colors.ink3,
                        size: 20,
                      ),
                      onTap: () => _showThresholdSheet(colors),
                    );
                  },
                ),
              ],
            ),
            _buildSectionHeader("ОПАСНАЯ ЗОНА", colors),
            _buildGroupCard(
              colors: colors,
              children: [
                _buildRowItem(
                  colors: colors,
                  icon: Icons.logout_rounded,
                  title: "Выйти",
                  subtitle: "Найденные дефекты останутся на карте",
                  trailing: _busy
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colors.ink3,
                          ),
                        )
                      : null,
                  onTap: _busy ? null : _handleLogout,
                ),
                _buildRowItem(
                  colors: colors,
                  icon: Icons.delete_outline_rounded,
                  iconColor: colors.s3,
                  iconBg: colors.s3Soft,
                  title: "Удалить аккаунт",
                  titleColor: colors.s3,
                  subtitle:
                      "Номер и профиль стираются, дефекты станут анонимными",
                  onTap: _busy ? null : () => _handleDeleteAccount(colors),
                ),
              ],
            ),
            const SizedBox(height: 28),
            Center(
              child: Text(
                _appVersionString,
                style: TextStyle(
                  fontFamily: AppTheme.fontMono,
                  fontSize: 11.5,
                  color: colors.ink3,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title, PolotnoColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 26, 0, 10),
      child: Text(
        title,
        style: TextStyle(
          fontFamily: AppTheme.fontMono,
          fontSize: 10,
          fontWeight: FontWeight.w500,
          letterSpacing: 1.5,
          color: colors.ink3,
        ),
      ),
    );
  }

  Widget _buildGroupCard({
    required PolotnoColors colors,
    required List<Widget> children,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: colors.surf,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.edge2),
      ),
      child: Column(
        children: List.generate(children.length, (index) {
          final isLast = index == children.length - 1;
          return Column(
            children: [
              children[index],
              if (!isLast) Divider(color: colors.edge2, height: 1),
            ],
          );
        }),
      ),
    );
  }

  Widget _buildRowItem({
    required PolotnoColors colors,
    required IconData icon,
    Color? iconColor,
    Color? iconBg,
    required String title,
    Color? titleColor,
    required String subtitle,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: iconBg ?? colors.surf2,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, color: iconColor ?? colors.ink2, size: 18),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontFamily: AppTheme.fontUi,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: titleColor ?? colors.ink,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontFamily: AppTheme.fontUi,
                      fontSize: 12.5,
                      color: colors.ink2,
                    ),
                  ),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

class _ChangePhoneSheet extends StatefulWidget {
  const _ChangePhoneSheet({required this.currentPhone});

  final String currentPhone;

  @override
  State<_ChangePhoneSheet> createState() => _ChangePhoneSheetState();
}

class _ChangePhoneSheetState extends State<_ChangePhoneSheet> {
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _codeCtrl = TextEditingController();

  bool _codeSent = false;
  bool _loading = false;
  String _phoneDigits = '';
  String? _devCode;
  String? _error;
  int _resendSeconds = 60;

  Timer? _resendTimer;
  Timer? _notifyTimer;
  Timer? _autoFillTimer;
  Timer? _autoVerifyTimer;
  int _otpSequence = 0;

  @override
  void dispose() {
    _cancelOtpAutomation();
    _resendTimer?.cancel();
    _phoneCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  void _cancelOtpAutomation() {
    _otpSequence++;
    _notifyTimer?.cancel();
    _autoFillTimer?.cancel();
    _autoVerifyTimer?.cancel();
    _notifyTimer = null;
    _autoFillTimer = null;
    _autoVerifyTimer = null;
  }

  void _startResendTimer() {
    _resendTimer?.cancel();
    setState(() => _resendSeconds = 60);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendSeconds <= 1) {
        timer.cancel();
        setState(() => _resendSeconds = 0);
      } else {
        setState(() => _resendSeconds--);
      }
    });
  }

  void _scheduleOtpDelivery(String code) {
    _cancelOtpAutomation();
    final seq = _otpSequence;

    _notifyTimer = Timer(const Duration(milliseconds: 500), () {
      if (!mounted || seq != _otpSequence || !_codeSent) return;
      unawaited(NotificationService.showOtpCode(code));
    });

    _autoFillTimer = Timer(const Duration(milliseconds: 1800), () {
      if (!mounted ||
          seq != _otpSequence ||
          !_codeSent ||
          _loading ||
          _codeCtrl.text.isNotEmpty) {
        return;
      }
      _codeCtrl.text = code;
      _autoVerifyTimer = Timer(const Duration(milliseconds: 350), () {
        if (!mounted || seq != _otpSequence || !_codeSent || _loading) return;
        _verifyCode(code);
      });
    });
  }

  String _extractDigits(String raw) {
    var digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 11 && (digits.startsWith('7') || digits.startsWith('8'))) {
      digits = digits.substring(1);
    }
    return digits;
  }

  Future<void> _requestCode() async {
    final digits = _extractDigits(_phoneCtrl.text);
    if (digits.length != 10) {
      setState(() => _error = 'Введите 10 цифр номера после +7');
      return;
    }

    _cancelOtpAutomation();
    setState(() {
      _loading = true;
      _error = null;
    });
    final fullPhone = '+7$digits';
    final res = await ApiService.requestPhoneChangeCode(fullPhone);
    if (!mounted) return;
    setState(() => _loading = false);

    if (res.success) {
      _startResendTimer();
      setState(() {
        _phoneDigits = digits;
        _codeSent = true;
        _devCode = res.code;
        _codeCtrl.clear();
      });
      if (res.code != null) {
        _scheduleOtpDelivery(res.code!);
      }
    } else {
      setState(() => _error = res.errorMessage ?? 'Не удалось отправить код');
    }
  }

  Future<void> _verifyCode(String rawCode) async {
    final code = rawCode.trim();
    if (code.length != 4 || _loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final res = await ApiService.confirmPhoneChange('+7$_phoneDigits', code);
    if (!mounted) return;
    setState(() => _loading = false);

    if (res.success) {
      Navigator.pop(context, res.phone ?? '+7$_phoneDigits');
    } else {
      setState(() => _error = res.errorMessage ?? 'Неверный код подтверждения');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(24, 16, 24, 24 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: colors.edge,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            _codeSent ? "Код подтверждения" : "Смена номера",
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: colors.ink,
              letterSpacing: -0.6,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _codeSent
                ? "Отправили код на +7$_phoneDigits. Подтвердите новый номер."
                : widget.currentPhone.isNotEmpty
                    ? "Текущий номер: ${widget.currentPhone}. Код придёт на новый номер."
                    : "Укажите новый номер телефона. На него придёт код подтверждения.",
            style: TextStyle(
              fontFamily: AppTheme.fontUi,
              fontSize: 13.5,
              color: colors.ink2,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 18),
          if (!_codeSent)
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              autofocus: true,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(11),
              ],
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              style: TextStyle(
                fontFamily: AppTheme.fontMono,
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: colors.ink,
              ),
              decoration: InputDecoration(
                prefixText: '+7 ',
                prefixStyle: TextStyle(
                  fontFamily: AppTheme.fontMono,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: colors.ink2,
                ),
                hintText: '9990000000',
                hintStyle: TextStyle(color: colors.ink3),
                filled: true,
                fillColor: colors.voidBg,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: colors.edge),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: colors.edge),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: colors.mark, width: 1.5),
                ),
              ),
            )
          else ...[
            if (_devCode != null) ...[
              InkWell(
                onTap: () {
                  _cancelOtpAutomation();
                  _codeCtrl.text = _devCode!;
                  _verifyCode(_devCode!);
                },
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: colors.voidBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.mark, width: 1.5),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.notifications_active_outlined,
                        size: 16,
                        color: colors.markInk,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        "Код в уведомлении: $_devCode",
                        style: TextStyle(
                          fontFamily: AppTheme.fontMono,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: colors.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
            ],
            TextField(
              controller: _codeCtrl,
              keyboardType: TextInputType.number,
              autofocus: true,
              textAlign: TextAlign.center,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(4),
              ],
              onChanged: (val) {
                _cancelOtpAutomation();
                if (_error != null) setState(() => _error = null);
                if (val.length == 4) {
                  _verifyCode(val);
                }
              },
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 24,
                fontWeight: FontWeight.w700,
                letterSpacing: 12,
                color: colors.ink,
              ),
              decoration: InputDecoration(
                hintText: '0000',
                hintStyle: TextStyle(color: colors.ink3, letterSpacing: 12),
                filled: true,
                fillColor: colors.voidBg,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: colors.edge),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: colors.edge),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: colors.mark, width: 1.5),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton(
                  onPressed: _loading
                      ? null
                      : () {
                          _cancelOtpAutomation();
                          setState(() {
                            _codeSent = false;
                            _error = null;
                          });
                        },
                  child: Text(
                    "Другой номер",
                    style: TextStyle(
                      fontFamily: AppTheme.fontUi,
                      color: colors.markInk,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: (_resendSeconds == 0 && !_loading)
                      ? _requestCode
                      : null,
                  child: Text(
                    _resendSeconds == 0
                        ? "Отправить снова"
                        : "Повторить · 0:${_resendSeconds.toString().padLeft(2, '0')}",
                    style: TextStyle(
                      fontFamily: AppTheme.fontUi,
                      color: _resendSeconds == 0 ? colors.markInk : colors.ink3,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: TextStyle(
                fontFamily: AppTheme.fontUi,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: colors.s3,
              ),
            ),
          ],
          const SizedBox(height: 18),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
              backgroundColor: colors.mark,
              foregroundColor: colors.onMark,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            onPressed: _loading
                ? null
                : (_codeSent
                    ? () => _verifyCode(_codeCtrl.text)
                    : _requestCode),
            child: _loading
                ? SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: colors.onMark,
                    ),
                  )
                : Text(
                    _codeSent ? "Подтвердить номер" : "Получить код",
                    style: const TextStyle(
                      fontFamily: AppTheme.fontUi,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _RecordThresholdSheet extends StatefulWidget {
  const _RecordThresholdSheet({required this.initialSpeed});

  final double initialSpeed;

  @override
  State<_RecordThresholdSheet> createState() => _RecordThresholdSheetState();
}

class _RecordThresholdSheetState extends State<_RecordThresholdSheet> {
  static const List<double> _presets = [20, 30, 40, 60];
  late double _value;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _value = RecordingSettings.clampSpeed(widget.initialSpeed);
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final saved = await RecordingSettings.saveMinSpeedKmh(_value);
    try {
      if (await FlutterForegroundTask.isRunningService) {
        FlutterForegroundTask.sendDataToTask('MIN_SPEED:$saved');
      }
    } catch (_) {}
    if (mounted) Navigator.pop(context, saved);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: colors.edge,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                "Порог записи",
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: colors.ink,
                  letterSpacing: -0.6,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: colors.markSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  "${_value.round()} км/ч",
                  style: TextStyle(
                    fontFamily: AppTheme.fontMono,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.markInk,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            "Дефекты полотна фиксируются при скорости не ниже выбранного порога. Сервер принимает события от 20 км/ч.",
            style: TextStyle(
              fontFamily: AppTheme.fontUi,
              fontSize: 13.5,
              color: colors.ink2,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 20),
          Slider(
            value: _value,
            min: kMinDefectSpeedKmh,
            max: kMaxRecordSpeedKmh,
            divisions: 12,
            activeColor: colors.mark,
            inactiveColor: colors.surf2,
            onChanged: (v) => setState(() => _value = v),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in _presets)
                ChoiceChip(
                  label: Text("${preset.round()} км/ч"),
                  selected: _value.round() == preset.round(),
                  selectedColor: colors.mark,
                  backgroundColor: colors.voidBg,
                  labelStyle: TextStyle(
                    fontFamily: AppTheme.fontUi,
                    fontWeight: FontWeight.w600,
                    color: _value.round() == preset.round()
                        ? colors.onMark
                        : colors.ink2,
                  ),
                  side: BorderSide(
                    color: _value.round() == preset.round()
                        ? colors.mark
                        : colors.edge2,
                  ),
                  onSelected: (_) => setState(() => _value = preset),
                ),
            ],
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
              backgroundColor: colors.mark,
              foregroundColor: colors.onMark,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            onPressed: _saving ? null : _save,
            child: const Text(
              "Сохранить",
              style: TextStyle(
                fontFamily: AppTheme.fontUi,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
