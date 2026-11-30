import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/auth_api.dart';
import '../services/recovery_api.dart';
import '../utils/app_colors.dart';
import '../utils/app_strings.dart';
import '../utils/auth_validators.dart';
import '../widgets/ui_kit.dart';

/// Recuperar acceso (S4-20, HU-32), con el mecanismo de S4-19: un código
/// de 6 dígitos por correo que vence a los 15 minutos (contrato §3.7 y
/// §3.8). Se abre sin sesión desde Iniciar sesión.
///
/// 1. **Correo:** "Enviar código" llama a `POST /api/auth/recover`. La
///    respuesta es la misma exista o no la cuenta, así que el aviso nunca
///    dice si el correo tiene cuenta.
/// 2. **Código y contraseña nueva:** "Cambiar contraseña" llama a
///    `POST /api/auth/reset`. Estados visibles:
///    - éxito: regresa a Iniciar sesión con el correo escrito y el aviso
///      "Tu contraseña cambió" (la API no abre sesión);
///    - código incorrecto, usado o **vencido**: el mensaje del contrato
///      bajo el campo del código, con "Enviar otro código" a la mano;
///    - 5 intentos fallidos (`429`): aviso arriba y se limpia el código;
///    - sin red o error del servidor: aviso arriba y se puede reintentar.
///
/// Cierra la pantalla con el correo cuando la contraseña cambió.
class RecoverScreen extends StatefulWidget {
  final String? initialEmail;

  const RecoverScreen({super.key, this.initialEmail});

  @override
  State<RecoverScreen> createState() => _RecoverScreenState();
}

class _RecoverScreenState extends State<RecoverScreen> {
  static final RegExp _sixDigits = RegExp(r'^\d{6}$');
  static const String codeFormat = 'Escribe el código de 6 dígitos';

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _email;
  final _code = TextEditingController();
  final _password = TextEditingController();

  /// `false`: se pide el correo. `true`: se pide el código y la contraseña.
  bool _codeStep = false;
  bool _submitted = false;
  bool _sending = false;
  bool _showPassword = false;
  Map<String, String> _serverFields = const {};
  String? _banner;
  String? _info;

  @override
  void initState() {
    super.initState();
    _email = TextEditingController(text: widget.initialEmail ?? '');
  }

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  String get _normalizedEmail => AuthValidators.normalizeEmail(_email.text);

  String? Function(String?) _validator(
    String field,
    String? Function(String?) local,
  ) {
    return (text) => _serverFields[field] ?? local(text);
  }

  static String? _codeRule(String? text) =>
      _sixDigits.hasMatch((text ?? '').trim()) ? null : codeFormat;

  void _clearServerError(String field) {
    if (_serverFields.containsKey(field) || _banner != null) {
      setState(() {
        _serverFields = Map.of(_serverFields)..remove(field);
        _banner = null;
      });
    }
  }

  void _start() {
    FocusScope.of(context).unfocus();
    setState(() {
      _submitted = true;
      _serverFields = const {};
      _banner = null;
    });
  }

  void _fail(Object error) {
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (error is ApiException) {
        if (error.code == ApiErrorCode.validationFailed &&
            error.fields.isNotEmpty) {
          _serverFields = error.fields;
          _info = null;
        } else {
          _banner = error.message;
          if (error.code == ApiErrorCode.tooManyAttempts) {
            // El código quedó invalidado: hay que pedir otro.
            _code.clear();
            _info = null;
          }
        }
      } else {
        _banner = NetworkException.message;
      }
    });
    if (_serverFields.isNotEmpty) _formKey.currentState!.validate();
  }

  /// Paso 1 y "Enviar otro código".
  Future<void> _sendCode() async {
    _start();
    if (!_codeStep && !_formKey.currentState!.validate()) return;
    final api = context.read<RecoveryApi>();
    final s = AppStrings.read(context);
    setState(() => _sending = true);
    try {
      await api.recover(_normalizedEmail);
      if (!mounted) return;
      if (_codeStep) {
        // "Enviar otro código": quita el error del código anterior sin
        // borrar la contraseña que ya se escribió.
        final password = _password.text;
        _formKey.currentState!.reset();
        _password.text = password;
      }
      setState(() {
        _sending = false;
        _codeStep = true;
        _submitted = false;
        _code.clear();
        _info = s.codeSentNotice;
      });
    } catch (e) {
      _fail(e);
    }
  }

  /// Paso 2.
  Future<void> _reset() async {
    _start();
    if (!_formKey.currentState!.validate()) return;
    final api = context.read<RecoveryApi>();
    setState(() => _sending = true);
    try {
      await api.reset(
        email: _normalizedEmail,
        code: _code.text.trim(),
        password: _password.text,
      );
      if (mounted) Navigator.of(context).pop(_normalizedEmail);
    } catch (e) {
      _fail(e);
    }
  }

  void _useOtherEmail() {
    setState(() {
      _codeStep = false;
      _submitted = false;
      _serverFields = const {};
      _banner = null;
      _info = null;
      _code.clear();
      _password.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(backgroundColor: AppColors.bg),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
          children: [
            Text(
              s.recoverTitle,
              key: const Key('recover-title'),
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: AppColors.text,
                letterSpacing: -0.8,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              s.recoverSubtitle,
              style: TextStyle(fontSize: 14, color: AppColors.text2),
            ),
            const SizedBox(height: 12),
            if (_info != null)
              _Notice(
                key: const Key('recover-info'),
                text: _info!,
                color: AppColors.green,
                icon: Icons.mark_email_read_outlined,
              ),
            if (_banner != null)
              _Notice(
                key: const Key('recover-banner'),
                text: _banner!,
                color: AppColors.red,
                icon: Icons.error_outline_rounded,
              ),
            Form(
              key: _formKey,
              autovalidateMode: _submitted
                  ? AutovalidateMode.onUserInteraction
                  : AutovalidateMode.disabled,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _codeStep ? _codeFields(s) : _emailFields(s),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _emailFields(AppStrings s) => [
    FieldLabel(s.emailLabel),
    TextFormField(
      key: const Key('recover-email'),
      controller: _email,
      enabled: !_sending,
      keyboardType: TextInputType.emailAddress,
      textInputAction: TextInputAction.done,
      autocorrect: false,
      autofillHints: const [AutofillHints.email],
      decoration: InputDecoration(hintText: s.emailHint),
      onChanged: (_) => _clearServerError('email'),
      onFieldSubmitted: (_) => _sending ? null : _sendCode(),
      validator: _validator('email', AuthValidators.email),
    ),
    SaveButton(
      key: const Key('recover-send'),
      label: s.sendCode,
      saving: _sending,
      onPressed: _sendCode,
    ),
  ];

  List<Widget> _codeFields(AppStrings s) => [
    FieldLabel(s.emailLabel),
    Row(
      children: [
        Expanded(
          child: Text(
            _normalizedEmail,
            key: const Key('recover-email-sent'),
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 15, color: AppColors.text),
          ),
        ),
        TextButton(
          key: const Key('recover-change-email'),
          onPressed: _sending ? null : _useOtherEmail,
          child: Text(s.useOtherEmail),
        ),
      ],
    ),
    FieldLabel(s.codeLabel),
    TextFormField(
      key: const Key('recover-code'),
      controller: _code,
      enabled: !_sending,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.next,
      maxLength: 6,
      autofillHints: const [AutofillHints.oneTimeCode],
      decoration: InputDecoration(hintText: s.codeHint, counterText: ''),
      onChanged: (_) => _clearServerError('code'),
      validator: _validator('code', _codeRule),
    ),
    FieldLabel(s.newPasswordLabel),
    TextFormField(
      key: const Key('recover-password'),
      controller: _password,
      enabled: !_sending,
      obscureText: !_showPassword,
      textInputAction: TextInputAction.done,
      autocorrect: false,
      enableSuggestions: false,
      autofillHints: const [AutofillHints.newPassword],
      decoration: InputDecoration(
        hintText: s.passwordHint,
        suffixIcon: IconButton(
          key: const Key('recover-toggle-password'),
          tooltip: _showPassword ? s.hidePassword : s.showPassword,
          icon: Icon(
            _showPassword
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
            color: AppColors.text2,
          ),
          onPressed: () => setState(() => _showPassword = !_showPassword),
        ),
      ),
      onChanged: (_) => _clearServerError('password'),
      onFieldSubmitted: (_) => _sending ? null : _reset(),
      validator: _validator('password', AuthValidators.newPassword),
    ),
    SaveButton(
      key: const Key('recover-submit'),
      label: s.changePassword,
      saving: _sending,
      onPressed: _reset,
    ),
    const SizedBox(height: 8),
    TextButton(
      key: const Key('recover-resend'),
      onPressed: _sending ? null : _sendCode,
      child: Text(s.resendCode),
    ),
  ];
}

class _Notice extends StatelessWidget {
  final String text;
  final Color color;
  final IconData icon;

  const _Notice({
    super.key,
    required this.text,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 13, color: AppColors.text),
            ),
          ),
        ],
      ),
    );
  }
}
