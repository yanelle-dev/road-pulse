import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api_service.dart';
import '../app_theme.dart';
import '../main_scaffold.dart';
import '../notification_service.dart';

enum AuthStep { start, phone, code, codeError, name, access }

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  AuthStep _step = AuthStep.start;
  bool _goingBack = false;

  String _phoneDigits = "";
  String _codeDigits = "";
  String? _devCode;
  int _resendTimerSeconds = 60;
  Timer? _resendTimer;
  Timer? _notifyTimer;
  Timer? _autoFillTimer;
  Timer? _autoVerifyTimer;
  int _otpSequence = 0;
  bool _isLoading = false;

  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _codeController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _cityController = TextEditingController();
  final TextEditingController _clearanceController = TextEditingController();

  @override
  void dispose() {
    _cancelOtpAutomation();
    _resendTimer?.cancel();
    _phoneController.dispose();
    _codeController.dispose();
    _nameController.dispose();
    _cityController.dispose();
    _clearanceController.dispose();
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

  void _scheduleOtpDelivery(String code) {
    _cancelOtpAutomation();
    final seq = _otpSequence;

    _notifyTimer = Timer(const Duration(milliseconds: 500), () {
      if (!mounted || seq != _otpSequence || _step != AuthStep.code) return;
      unawaited(NotificationService.showOtpCode(code));
    });

    _autoFillTimer = Timer(const Duration(milliseconds: 1800), () {
      if (!mounted ||
          seq != _otpSequence ||
          _step != AuthStep.code ||
          _isLoading ||
          _codeDigits.isNotEmpty) {
        return;
      }
      _codeController.text = code;
      setState(() => _codeDigits = code);

      _autoVerifyTimer = Timer(const Duration(milliseconds: 350), () {
        if (!mounted ||
            seq != _otpSequence ||
            _step != AuthStep.code ||
            _isLoading) {
          return;
        }
        _handleVerifyCode(code);
      });
    });
  }

  void _goToStep(AuthStep next, {bool back = false}) {
    if (next == AuthStep.start || next == AuthStep.access) {
      FocusScope.of(context).unfocus();
    }
    setState(() {
      _goingBack = back;
      _step = next;
    });
  }

  void _startTimer() {
    _resendTimer?.cancel();
    setState(() => _resendTimerSeconds = 60);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendTimerSeconds <= 1) {
        timer.cancel();
        setState(() => _resendTimerSeconds = 0);
      } else {
        setState(() => _resendTimerSeconds--);
      }
    });
  }

  Future<void> _handleRequestCode() async {
    _cancelOtpAutomation();
    setState(() => _isLoading = true);
    final phone = "+7$_phoneDigits";
    final code = await ApiService.requestCode(phone);
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (code != null) {
      _startTimer();
      final devCode = code.isNotEmpty ? code : null;
      _codeController.clear();
      setState(() {
        _goingBack = false;
        _devCode = devCode;
        _codeDigits = "";
        _step = AuthStep.code;
      });
      if (devCode != null) {
        _scheduleOtpDelivery(devCode);
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Ошибка отправки запроса. Проверьте сеть."),
        ),
      );
    }
  }

  Future<void> _handleVerifyCode(String code) async {
    setState(() => _isLoading = true);
    final phone = "+7$_phoneDigits";
    final result = await ApiService.verifyCode(phone, code);
    setState(() => _isLoading = false);

    if (!mounted) return;

    if (result.success) {
      if (result.isNewUser) {
        _goToStep(AuthStep.name);
      } else {
        Navigator.pushAndRemoveUntil(
          context,
          polotnoRoute(const MainScaffold()),
          (route) => false,
        );
      }
    } else {
      setState(() => _step = AuthStep.codeError);
    }
  }

  Future<void> _handleSaveProfileAndContinue() async {
    final name = _nameController.text.trim();
    final city = _cityController.text.trim();
    final clearanceText = _clearanceController.text.trim();

    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Пожалуйста, укажите ваше имя")),
      );
      return;
    }

    if (city.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Пожалуйста, укажите ваш город")),
      );
      return;
    }

    final clearance = int.tryParse(clearanceText) ?? 0;

    await ApiService.updateProfile(
      name: name,
      city: city,
      clearance: clearance,
    );
    if (!mounted) return;
    _goToStep(AuthStep.access);
  }

  String _extractPhoneDigits(String raw) {
    var digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 11 &&
        (digits.startsWith('7') || digits.startsWith('8'))) {
      digits = digits.substring(1);
    }
    return digits.length > 10 ? digits.substring(0, 10) : digits;
  }

  String _formatPhone(String raw) {
    String res = "";
    const mask = "(###) ###-##-##";
    int di = 0;
    for (int i = 0; i < mask.length; i++) {
      if (mask[i] == '#') {
        if (di < raw.length) {
          res += raw[di++];
        } else {
          break;
        }
      } else {
        if (di >= raw.length && di > 0) break;
        res += mask[i];
      }
    }
    return res;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Scaffold(
      backgroundColor: colors.voidBg,
      body: SafeArea(
        child: ClipRect(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 340),
            reverseDuration: const Duration(milliseconds: 340),
            switchInCurve: kPolotnoEase,
            switchOutCurve: kPolotnoEase.flipped,
            transitionBuilder: (child, animation) {
              final currentKey = ValueKey(
                (_step == AuthStep.code || _step == AuthStep.codeError)
                    ? 'code'
                    : _step.name,
              );
              final isIncoming = child.key == currentKey;
              final dir = _goingBack ? -1.0 : 1.0;
              final beginOffset = Offset(
                isIncoming ? 1.0 * dir : -1.0 * dir,
                0,
              );
              return SlideTransition(
                position: Tween<Offset>(
                  begin: beginOffset,
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              );
            },
            child: ColoredBox(
              key: ValueKey(
                (_step == AuthStep.code || _step == AuthStep.codeError)
                    ? 'code'
                    : _step.name,
              ),
              color: colors.voidBg,
              child: SizedBox.expand(
                child: switch (_step) {
                  AuthStep.start => _buildStartStep(colors),
                  AuthStep.phone => _buildPhoneStep(colors),
                  AuthStep.code || AuthStep.codeError => _buildCodeStep(colors),
                  AuthStep.name => _buildNameStep(colors),
                  AuthStep.access => _buildAccessStep(colors),
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStartStep(PolotnoColors colors) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _HazardTape(width: 74),
                const SizedBox(height: 28),
                Text.rich(
                  TextSpan(
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 40,
                      fontWeight: FontWeight.w800,
                      color: colors.ink,
                      height: 0.97,
                      letterSpacing: -2.0,
                    ),
                    children: [
                      const TextSpan(text: "Дорога\nпишется\n"),
                      TextSpan(
                        text: "сама",
                        style: TextStyle(color: colors.markInk),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  "Общая карта ям, которую строят водители. Чтобы ваш вклад засчитывался, нужен номер телефона — больше ничего.",
                  style: TextStyle(
                    fontFamily: AppTheme.fontUi,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    color: colors.ink2,
                    height: 1.45,
                    letterSpacing: -0.1,
                  ),
                ),
                const SizedBox(height: 34),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              children: [
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                    backgroundColor: colors.mark,
                    foregroundColor: colors.onMark,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  onPressed: () => _goToStep(AuthStep.phone),
                  child: const Text(
                    "Войти по номеру",
                    style: TextStyle(
                      fontFamily: AppTheme.fontUi,
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text.rich(
                  TextSpan(
                    style: TextStyle(
                      fontFamily: AppTheme.fontUi,
                      fontSize: 11.5,
                      color: colors.ink3,
                      height: 1.4,
                    ),
                    children: [
                      const TextSpan(text: "Продолжая, вы принимаете "),
                      TextSpan(
                        text: "условия",
                        style: TextStyle(
                          color: colors.markInk,
                          fontWeight: FontWeight.w600,
                          decoration: TextDecoration.underline,
                          decorationColor: colors.markLine,
                        ),
                      ),
                      const TextSpan(text: " и "),
                      TextSpan(
                        text: "политику конфиденциальности",
                        style: TextStyle(
                          color: colors.markInk,
                          fontWeight: FontWeight.w600,
                          decoration: TextDecoration.underline,
                          decorationColor: colors.markLine,
                        ),
                      ),
                    ],
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhoneStep(PolotnoColors colors) {
    final bool canProceed = _phoneDigits.length == 10 && !_isLoading;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildBackButton(
            colors,
            () => _goToStep(AuthStep.start, back: true),
          ),
          const SizedBox(height: 20),
          Text(
            "Ваш номер\nтелефона",
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 31,
              fontWeight: FontWeight.w800,
              color: colors.ink,
              height: 1.05,
              letterSpacing: -1.0,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            "Отправим короткий код в SMS. Номер виден только вам — в приложении отображается только имя.",
            style: TextStyle(
              fontFamily: AppTheme.fontUi,
              fontSize: 14,
              color: colors.ink2,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 24),
          TextField(
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            autofocus: true,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(11),
            ],
            onChanged: (val) => setState(
              () => _phoneDigits = _extractPhoneDigits(val),
            ),
            onSubmitted: (_) {
              if (canProceed) _handleRequestCode();
            },
            style: TextStyle(
              fontFamily: AppTheme.fontMono,
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: colors.ink,
            ),
            decoration: InputDecoration(
              prefixIcon: Padding(
                padding: const EdgeInsets.only(left: 16, right: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text("🇷🇺 ", style: TextStyle(fontSize: 16)),
                    Text(
                      "+7",
                      style: TextStyle(
                        fontFamily: AppTheme.fontMono,
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: colors.ink2,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(width: 1, height: 24, color: colors.edge2),
                  ],
                ),
              ),
              hintText: "9990000000",
              hintStyle: TextStyle(color: colors.ink3),
              filled: true,
              fillColor: colors.surf,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 18,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(color: colors.edge),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(
                  color: canProceed ? colors.mark : colors.edge,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(color: colors.mark, width: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
              backgroundColor: canProceed ? colors.mark : colors.surf2,
              foregroundColor: canProceed ? colors.onMark : colors.ink3,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            onPressed: canProceed ? _handleRequestCode : null,
            child: _isLoading
                ? SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: colors.onMark,
                    ),
                  )
                : const Text(
                    "Получить код",
                    style: TextStyle(
                      fontFamily: AppTheme.fontUi,
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildCodeStep(PolotnoColors colors) {
    final bool isError = _step == AuthStep.codeError;
    final bool canVerify = _codeDigits.length == 4 && !_isLoading;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildBackButton(
            colors,
            () {
              _cancelOtpAutomation();
              _goToStep(AuthStep.phone, back: true);
            },
          ),
          const SizedBox(height: 20),
          Text(
            "Код из SMS",
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 31,
              fontWeight: FontWeight.w800,
              color: colors.ink,
              letterSpacing: -1.0,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            "Отправили на +7 ${_formatPhone(_phoneDigits)}",
            style: TextStyle(
              fontFamily: AppTheme.fontUi,
              fontSize: 14.5,
              color: colors.ink2,
            ),
          ),
          if (_devCode != null) ...[
            const SizedBox(height: 14),
            InkWell(
              onTap: () {
                _cancelOtpAutomation();
                _codeController.text = _devCode!;
                setState(() => _codeDigits = _devCode!);
                _handleVerifyCode(_devCode!);
              },
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: colors.surf,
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
                      "Код отправлен в уведомлении: $_devCode",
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
          ],
          const SizedBox(height: 22),
          TextField(
            controller: _codeController,
            keyboardType: TextInputType.number,
            autofocus: true,
            textAlign: TextAlign.center,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            onChanged: (val) {
              _cancelOtpAutomation();
              setState(() {
                _codeDigits = val;
                if (_step == AuthStep.codeError) _step = AuthStep.code;
              });
              if (val.length == 4 && !_isLoading) {
                _handleVerifyCode(val);
              }
            },
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 28,
              fontWeight: FontWeight.w700,
              letterSpacing: 14,
              color: isError ? colors.s3 : colors.ink,
            ),
            decoration: InputDecoration(
              hintText: "0000",
              hintStyle: TextStyle(color: colors.ink3, letterSpacing: 14),
              filled: true,
              fillColor: colors.surf,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 18,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(
                  color: isError ? colors.s3 : colors.edge,
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(
                  color: isError ? colors.s3 : colors.edge,
                  width: isError ? 1.5 : 1.0,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(
                  color: isError ? colors.s3 : colors.mark,
                  width: 1.5,
                ),
              ),
            ),
          ),
          if (isError) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  color: colors.s3,
                  size: 16,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    "Неверный код. Введите актуальный код подтверждения",
                    style: TextStyle(
                      fontFamily: AppTheme.fontUi,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: colors.s3,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
              backgroundColor: canVerify ? colors.mark : colors.surf2,
              foregroundColor: canVerify ? colors.onMark : colors.ink3,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            onPressed: canVerify ? () => _handleVerifyCode(_codeDigits) : null,
            child: _isLoading
                ? SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: colors.onMark,
                    ),
                  )
                : const Text(
                    "Подтвердить",
                    style: TextStyle(
                      fontFamily: AppTheme.fontUi,
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: () {
                  _cancelOtpAutomation();
                  _goToStep(AuthStep.phone, back: true);
                },
                child: Text(
                  "Изменить номер",
                  style: TextStyle(
                    fontFamily: AppTheme.fontUi,
                    fontWeight: FontWeight.w600,
                    color: colors.markInk,
                  ),
                ),
              ),
              TextButton(
                onPressed: _resendTimerSeconds == 0 && !_isLoading
                    ? _handleRequestCode
                    : null,
                child: Text(
                  _resendTimerSeconds == 0
                      ? "Отправить снова"
                      : "Отправить снова · 0:${_resendTimerSeconds.toString().padLeft(2, '0')}",
                  style: TextStyle(
                    fontFamily: AppTheme.fontUi,
                    fontWeight: FontWeight.w600,
                    color: _resendTimerSeconds == 0
                        ? colors.markInk
                        : colors.ink3,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildNameStep(PolotnoColors colors) {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 20),
          Text(
            "Как к вам\nобращаться?",
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 31,
              fontWeight: FontWeight.w800,
              color: colors.ink,
              height: 1.05,
              letterSpacing: -1.0,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            "Имя и город обязательны. Клиренс машины можно указать позже.",
            style: TextStyle(
              fontFamily: AppTheme.fontUi,
              fontSize: 14.5,
              color: colors.ink2,
            ),
          ),
          const SizedBox(height: 24),
          _buildEditableInputTile(
            colors: colors,
            icon: Icons.person_outline_rounded,
            controller: _nameController,
            hint: "Ваше имя (обязательно)",
          ),
          const SizedBox(height: 12),
          _buildEditableInputTile(
            colors: colors,
            icon: Icons.location_on_outlined,
            controller: _cityController,
            hint: "Город (обязательно, например, Москва)",
          ),
          const SizedBox(height: 12),
          _buildEditableInputTile(
            colors: colors,
            icon: Icons.directions_car_outlined,
            controller: _clearanceController,
            hint: "Клиренс машины в мм (не обязательно)",
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 14),
          Text(
            "Если клиренс не указан, приложение использует стандартную оценку качества покрытия.",
            style: TextStyle(
              fontFamily: AppTheme.fontUi,
              fontSize: 12.5,
              color: colors.ink3,
            ),
          ),
          const SizedBox(height: 36),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
              backgroundColor: colors.mark,
              foregroundColor: colors.onMark,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            onPressed: _handleSaveProfileAndContinue,
            child: Text(
              "Продолжить",
              style: TextStyle(
                fontFamily: AppTheme.fontUi,
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  Widget _buildAccessStep(PolotnoColors colors) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Spacer(),
          const _HazardTape(width: 74),
          const SizedBox(height: 26),
          Text.rich(
            TextSpan(
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 36,
                fontWeight: FontWeight.w800,
                color: colors.ink,
                height: 1.0,
                letterSpacing: -1.5,
              ),
              children: [
                const TextSpan(text: "Последний\n"),
                TextSpan(
                  text: "шаг",
                  style: TextStyle(color: colors.markInk),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            "Чтобы записывать дорогу, приложению нужны два доступа. Оба можно отозвать в любой момент.",
            style: TextStyle(
              fontFamily: AppTheme.fontUi,
              fontSize: 15,
              color: colors.ink2,
            ),
          ),
          const SizedBox(height: 26),
          _buildAccessItem(
            colors,
            Icons.location_on_outlined,
            "Геопозиция, в том числе в фоне",
            "Чтобы привязать удар к точке дороги, а не к моменту времени",
          ),
          Divider(color: colors.edge2, height: 26),
          _buildAccessItem(
            colors,
            Icons.show_chart_rounded,
            "Акселерометр",
            "Читаем только вибрацию корпуса. Ни камеры, ни микрофона",
          ),
          Divider(color: colors.edge2, height: 26),
          _buildAccessItem(
            colors,
            Icons.shield_outlined,
            "Только карта дефектов",
            "Маршруты не сохраняются, номер не показывается другим",
          ),
          const Spacer(),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
              backgroundColor: colors.mark,
              foregroundColor: colors.onMark,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            onPressed: () {
              Navigator.pushAndRemoveUntil(
                context,
                polotnoRoute(const MainScaffold()),
                (route) => false,
              );
            },
            child: Text(
              "Разрешить и поехали",
              style: TextStyle(
                fontFamily: AppTheme.fontUi,
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: Text(
              "Без геопозиции карта работает, но запись — нет",
              style: TextStyle(
                fontFamily: AppTheme.fontUi,
                fontSize: 11.5,
                color: colors.ink3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBackButton(PolotnoColors colors, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(13),
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: colors.surf,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: colors.edge2),
        ),
        child: Icon(Icons.arrow_back_rounded, color: colors.ink, size: 18),
      ),
    );
  }

  Widget _buildEditableInputTile({
    required PolotnoColors colors,
    required IconData icon,
    required TextEditingController controller,
    required String hint,
    TextInputType keyboardType = TextInputType.text,
  }) {
    return Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: colors.surf,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: colors.edge),
      ),
      child: Row(
        children: [
          Icon(icon, color: colors.ink3, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: controller,
              keyboardType: keyboardType,
              style: TextStyle(
                fontFamily: AppTheme.fontUi,
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                color: colors.ink,
              ),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(
                  fontFamily: AppTheme.fontUi,
                  fontSize: 14.5,
                  color: colors.ink3,
                ),
                border: InputBorder.none,
                isDense: true,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAccessItem(
    PolotnoColors colors,
    IconData icon,
    String title,
    String desc,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: colors.surf2,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, color: colors.markInk, size: 18),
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
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: colors.ink,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                desc,
                style: TextStyle(
                  fontFamily: AppTheme.fontUi,
                  fontSize: 12.5,
                  color: colors.ink2,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

}

class _HazardTape extends StatelessWidget {
  const _HazardTape({required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: CustomPaint(
        size: Size(width, 6),
        painter: const _HazardTapePainter(),
      ),
    );
  }
}

class _HazardTapePainter extends CustomPainter {
  const _HazardTapePainter();

  static const double _stripe = 9.0;
  static const Color _yellow = Color(0xFFFFD21E);
  static const Color _black = Color(0xFF101113);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = _black);
    final paint = Paint()..color = _yellow;
    final h = size.height;
    final period = _stripe * 2;
    for (double x = -h * 2; x < size.width + h * 2; x += period) {
      final path = Path()
        ..moveTo(x, h)
        ..lineTo(x + _stripe, h)
        ..lineTo(x + _stripe + h, 0)
        ..lineTo(x + h, 0)
        ..close();
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _HazardTapePainter oldDelegate) => false;
}