import 'package:hue_quito/widgets/brand_logo.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hue_quito/theme/theme.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/models/data_consent.dart';
import 'package:hue_quito/widgets/data_consent_box.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  /// Ruta a la que vuelve después de crear la cuenta.
  final String? next;

  const RegisterScreen({super.key, this.next});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _privacyAccepted = false;
  String? _errorMessage;

  void _registerWithEmail() async {
    final name = _nameController.text.trim();
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final confirm = _confirmPasswordController.text;

    if (name.isEmpty || email.isEmpty || password.isEmpty || confirm.isEmpty) {
      setState(() => _errorMessage = 'Por favor, llena todos los campos');
      return;
    }
    
    if (password != confirm) {
      setState(() => _errorMessage = 'Las contraseñas no coinciden');
      return;
    }
    
    if (password.length < 8) {
      setState(() => _errorMessage = 'La contraseña debe tener al menos 8 caracteres');
      return;
    }

    if (!_privacyAccepted) {
      setState(() => _errorMessage = 'Para crear tu cuenta, autoriza el uso de tus datos (casilla de abajo).');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final userCred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      
      final uid = userCred.user!.uid;

      final cleanEmail = email.toLowerCase();

      // El perfil siempre se crea como comensal ('user'). Si el correo tiene una
      // invitación de encargado, syncBusinessRole lo asciende de forma permitida por las reglas.
      await FirebaseFirestore.instance.collection('users').doc(uid).set({
        'uid': uid,
        'email': cleanEmail,
        'name': name,
        'profilePicUrl': 'https://ui-avatars.com/api/?name=${Uri.encodeComponent(name)}&background=random',
        'role': 'user',
        'gamification': {
          'level': 1,
          'points': 0,
          'totalStamps': 0,
          'title': 'Turista Novato',
          'huecaStamps': {},
        },
        'preferences': {},
        'favoriteHuecas': [],
        'subscribedHuecas': [],
        'createdAt': FieldValue.serverTimestamp(),
        // Constancia de la autorización de datos (LOPDP, art. 8)
        'privacyConsent': accountConsentRecord(isEn: false, acceptedAt: FieldValue.serverTimestamp()),
      });

      final userRepo = ref.read(userRepositoryProvider);

      // Migrar sellos y cromos acumulados en modo invitado
      try {
        await userRepo.migrateGuestDataToUser(uid);
      } catch (_) {}

      // Releer el perfil recién creado (evita que se quede mostrando "Usuario")
      ref.invalidate(currentUserProvider);
      bool isBranchManager = false;
      try {
        final userModel = await ref.read(currentUserProvider.future);
        if (userModel != null) {
          isBranchManager = await userRepo.syncBusinessRole(userModel);
          if (isBranchManager) {
            ref.invalidate(currentUserProvider);
            await ref.read(currentUserProvider.future);
          }
        }
      } catch (_) {}

      if (mounted) {
        if (isBranchManager) {
          context.go('/business/dashboard');
        } else {
          final next = widget.next;
          context.go(next != null && next.startsWith('/') ? next : '/home');
        }
      }
    } on FirebaseAuthException catch (e) {
      setState(() {
        _errorMessage = _registerErrorMessage(e.code);
        _isLoading = false;
      });
    } catch (_) {
      setState(() {
        _errorMessage = 'No se pudo crear la cuenta. Inténtalo de nuevo.';
        _isLoading = false;
      });
    }
  }

  String _registerErrorMessage(String code) {
    switch (code) {
      case 'email-already-in-use':
        return 'Ya existe una cuenta con este correo. Inicia sesión o recupera tu contraseña.';
      case 'invalid-email':
        return 'El correo electrónico no es válido.';
      case 'weak-password':
        return 'La contraseña es muy débil. Usa al menos 8 caracteres.';
      case 'network-request-failed':
        return 'Sin conexión a internet. Revisa tu red e inténtalo de nuevo.';
      case 'too-many-requests':
        return 'Demasiados intentos. Espera un momento e inténtalo de nuevo.';
      default:
        return 'No se pudo crear la cuenta. Inténtalo de nuevo.';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Crear Cuenta'),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const HueQuitoLogo.symbol(height: 75),
              const SizedBox(height: 16),
              Text(
                'Únete a HueQuito',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: AppTheme.primary,
                    ),
              ),
              SizedBox(height: 32),
              
              if (_errorMessage != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(_errorMessage!, style: TextStyle(color: Colors.red)),
                ),

              // Name
              TextField(
                controller: _nameController,
                decoration: InputDecoration(
                  labelText: 'Nombre y Apellido',
                  prefixIcon: Icon(Icons.person),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(9999)),
                ),
              ),
              SizedBox(height: 16),

              // Email
              TextField(
                controller: _emailController,
                decoration: InputDecoration(
                  labelText: 'Correo Electrónico',
                  prefixIcon: Icon(Icons.email),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(9999)),
                ),
              ),
              SizedBox(height: 16),
              
              // Password
              TextField(
                controller: _passwordController,
                obscureText: _obscurePassword,
                decoration: InputDecoration(
                  labelText: 'Contraseña',
                  prefixIcon: Icon(Icons.lock),
                  suffixIcon: IconButton(
                    icon: Icon(_obscurePassword ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                  ),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(9999)),
                ),
              ),
              SizedBox(height: 16),
              
              // Confirm Password
              TextField(
                controller: _confirmPasswordController,
                obscureText: _obscureConfirm,
                decoration: InputDecoration(
                  labelText: 'Confirmar Contraseña',
                  prefixIcon: Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    icon: Icon(_obscureConfirm ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
                  ),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(9999)),
                ),
              ),
              SizedBox(height: 20),
              DataConsentBox(
                value: _privacyAccepted,
                isEn: false,
                onChanged: (v) => setState(() => _privacyAccepted = v),
                text: accountConsentText(isEn: false),
                details: accountConsentDetails(isEn: false),
              ),
              SizedBox(height: 24),

              _isLoading
                  ? CircularProgressIndicator()
                  : SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _registerWithEmail,
                        style: ElevatedButton.styleFrom(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9999)),
                        ),
                        child: Text('Registrarse', style: TextStyle(fontSize: 16)),
                      ),
                    ),
              
              SizedBox(height: 16),
              TextButton(
                onPressed: () => context.pop(),
                child: Text('¿Ya tienes cuenta? Inicia sesión aquí'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
