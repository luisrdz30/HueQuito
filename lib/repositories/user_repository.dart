import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:hue_quito/models/data_consent.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:hue_quito/repositories/route_repository.dart';
import 'package:hue_quito/services/loyalty_service.dart';
import 'package:hue_quito/models/user_food_profile.dart';

class UserModel {
  final String uid;
  final String name;
  final String email;
  final String profilePicUrl;
  final Map<String, dynamic> gamification;
  final Map<String, dynamic> preferences;
  final List<dynamic> sectorAlbums;
  final List<String> favoriteHuecas; // will populate later
  final List<String> subscribedHuecas; // huecas for push/local notifications
  final String role;
  final String? managedHuecaId;
  final String? managedBranchId;

  /// Perfil gastronómico del quiz nuevo (null si nunca lo hizo).
  final UserFoodProfile? foodProfile;

  /// Constancia de la autorización de datos de la cuenta (LOPDP). Vacío si aún no acepta.
  final Map<String, dynamic> privacyConsent;

  bool get hasPrivacyConsent => privacyConsent['accepted'] == true;

  UserModel({
    required this.uid,
    required this.name,
    required this.email,
    required this.profilePicUrl,
    required this.gamification,
    required this.preferences,
    required this.sectorAlbums,
    this.favoriteHuecas = const [],
    this.subscribedHuecas = const [],
    this.role = 'user',
    this.managedHuecaId,
    this.managedBranchId,
    this.foodProfile,
    this.privacyConsent = const {},
  });

  /// Perfil del quiz nuevo o, si no lo tiene, el armado con la persona del quiz viejo.
  UserFoodProfile? get effectiveFoodProfile {
    if (foodProfile != null) return foodProfile;
    final persona = preferences['persona']?.toString() ?? '';
    if (persona.isEmpty) return null;
    return UserFoodProfile.fromLegacyPersona(persona, sector: preferences['sector']?.toString());
  }

  /// Sin foto (o con la imagen genérica de antes) se muestran las iniciales del nombre.
  static String _avatarOrInitials(String? url, String? name) {
    if (url != null && url.trim().isNotEmpty && !url.contains('placeholder')) return url;
    final n = (name == null || name.trim().isEmpty) ? 'Usuario' : name.trim();
    return 'https://ui-avatars.com/api/?name=${Uri.encodeComponent(n)}&background=random';
  }

  factory UserModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return UserModel(
      uid: doc.id,
      name: data['name'] ?? 'Usuario',
      email: data['email'] ?? '',
      role: data['role'] ?? 'user',
      profilePicUrl: _avatarOrInitials(data['profilePicUrl']?.toString(), data['name']?.toString()),
      gamification: data['gamification'] ?? {'totalStamps': 0, 'level': 1, 'title': 'Novato'},
      preferences: data['preferences'] ?? {'favoriteDishes': [], 'dietaryRestrictions': []},
      sectorAlbums: [], // Load separately or assume empty for now
      favoriteHuecas: List<String>.from(data['favoriteHuecas'] ?? []),
      subscribedHuecas: List<String>.from(data['subscribedHuecas'] ?? []),
      managedHuecaId: data['managedHuecaId'] as String?,
      managedBranchId: data['managedBranchId'] as String?,
      foodProfile: UserFoodProfile.fromMap(data['perfilGastronomico']),
      privacyConsent: data['privacyConsent'] is Map ? Map<String, dynamic>.from(data['privacyConsent']) : const {},
    );
  }
}

class UserRepository {
  final FirebaseFirestore? _firestore;
  final FirebaseAuth? _firebaseAuth;

  UserRepository({FirebaseFirestore? firestore, FirebaseAuth? auth})
      : _firestore = firestore,
        _firebaseAuth = auth;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;
  FirebaseAuth get _auth => _firebaseAuth ?? FirebaseAuth.instance;

  /// Guarda que el usuario aceptó el tratamiento de los datos de su cuenta.
  Future<void> acceptPrivacyConsent(String uid, {required bool isEn}) async {
    await _db.collection('users').doc(uid).set({
      'privacyConsent': accountConsentRecord(isEn: isEn, acceptedAt: FieldValue.serverTimestamp()),
    }, SetOptions(merge: true));
  }

  Future<UserModel?> getCurrentUser() async {
    final user = _auth.currentUser;
    if (user == null) return null;

    try {
      final docRef = _db.collection('users').doc(user.uid);
      var doc = await docRef.get();
      
      if (!doc.exists) {
        // Create the user document with default values
        await docRef.set({
          'uid': user.uid,
          'name': user.displayName ?? 'Usuario',
          'email': user.email ?? '',
          'role': 'user',
          'profilePicUrl': user.photoURL ?? 'https://ui-avatars.com/api/?name=${user.displayName ?? 'Usuario'}&background=random',
          'gamification': {'totalStamps': 0, 'level': 1, 'title': 'Novato'},
          'preferences': {'favoriteDishes': [], 'dietaryRestrictions': []},
          'favoriteHuecas': [],
          'createdAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        doc = await docRef.get();
      }
      
      if (doc.exists) {
        UserModel userModel = UserModel.fromFirestore(doc);

        // If Firestore had a placeholder name/pic, but Google Auth has real name/photo, sync them!
        final googleName = user.displayName;
        final googlePhoto = user.photoURL;
        final bool shouldUpdateName = googleName != null &&
            googleName.trim().isNotEmpty &&
            (userModel.name == 'Usuario' || userModel.name == 'Invitado' || userModel.name.trim().isEmpty);
        final bool shouldUpdatePhoto = googlePhoto != null &&
            googlePhoto.trim().isNotEmpty &&
            (userModel.profilePicUrl.isEmpty ||
                userModel.profilePicUrl.contains('placeholder') ||
                userModel.profilePicUrl.contains('ui-avatars'));

        if (shouldUpdateName || shouldUpdatePhoto) {
          final updates = <String, dynamic>{};
          if (shouldUpdateName) updates['name'] = googleName;
          if (shouldUpdatePhoto) updates['profilePicUrl'] = googlePhoto;
          if (user.email != null && user.email!.isNotEmpty && userModel.email.isEmpty) {
            updates['email'] = user.email;
          }
          try {
            await docRef.set(updates, SetOptions(merge: true));
            userModel = UserModel(
              uid: userModel.uid,
              name: shouldUpdateName ? googleName : userModel.name,
              email: updates.containsKey('email') ? user.email! : userModel.email,
              role: userModel.role,
              profilePicUrl: shouldUpdatePhoto ? googlePhoto : userModel.profilePicUrl,
              gamification: userModel.gamification,
              preferences: userModel.preferences,
              sectorAlbums: userModel.sectorAlbums,
              favoriteHuecas: userModel.favoriteHuecas,
              subscribedHuecas: userModel.subscribedHuecas,
              managedHuecaId: userModel.managedHuecaId,
              managedBranchId: userModel.managedBranchId,
            );
          } catch (_) {}
        }

        // Also fetch sector albums safely
        try {
          final albums = await _db.collection('users').doc(user.uid).collection('sector_albums').get();
          userModel.sectorAlbums.addAll(albums.docs.map((d) => d.data()).toList());
        } catch (albumError) {
          debugPrint('Warning: error fetching sector albums: $albumError');
        }

        return userModel;
      }
    } catch (e) {
      debugPrint('Error fetching user: $e');
    }

    // Resilient fallback: If Firebase Auth is authenticated, NEVER return null (which drops to guest mode)!
    return UserModel(
      uid: user.uid,
      name: (user.displayName != null && user.displayName!.trim().isNotEmpty) ? user.displayName! : 'Usuario',
      email: user.email ?? '',
      role: 'user',
      profilePicUrl: user.photoURL ?? 'https://ui-avatars.com/api/?name=${user.displayName ?? 'Usuario'}&background=random',
      gamification: {'totalStamps': 0, 'level': 1, 'title': 'Novato'},
      preferences: {'favoriteDishes': [], 'dietaryRestrictions': []},
      sectorAlbums: [],
      favoriteHuecas: [],
    );
  }
  
  Future<void> toggleFavorite(String huecaId) async {
    final user = _auth.currentUser;
    if (user == null) return;
    final docRef = _db.collection('users').doc(user.uid);
    final doc = await docRef.get();
    if (!doc.exists) return;
    final data = doc.data() as Map<String, dynamic>;
    final currentFavs = List<String>.from(data['favoriteHuecas'] ?? []);
    final bool wasFavorite = currentFavs.contains(huecaId);

    // Cambios atómicos: no se sobrescribe la lista completa ni se leen perfiles ajenos
    await docRef.update({
      'favoriteHuecas': wasFavorite
          ? FieldValue.arrayRemove([huecaId])
          : FieldValue.arrayUnion([huecaId]),
    });
    try {
      await _db.collection('huecas').doc(huecaId).update({
        'metrics.favoriteCount': FieldValue.increment(wasFavorite ? -1 : 1),
      });
    } catch (e) {
      debugPrint('No se pudo actualizar favoriteCount de $huecaId: $e');
    }
  }

  Future<void> toggleNotificationSubscription(String huecaId) async {
    final user = _auth.currentUser;
    if (user == null) return;
    final docRef = _db.collection('users').doc(user.uid);
    final doc = await docRef.get();
    if (doc.exists) {
      final data = doc.data() as Map<String, dynamic>;
      final currentSubs = List<String>.from(data['subscribedHuecas'] ?? []);
      if (currentSubs.contains(huecaId)) {
        currentSubs.remove(huecaId);
      } else {
        currentSubs.add(huecaId);
      }
      await docRef.update({'subscribedHuecas': currentSubs});
    }
  }

  /// Sincroniza el rol de negocio del usuario al iniciar sesión o registrarse.
  /// - Dueño real de una hueca (ownerId == uid) -> 'business' + managedHuecaId.
  /// - Encargado con invitación en branch_invitations/{correo} -> 'business' + sucursal.
  /// - Si ya no administra nada, vuelve a 'user'.
  /// Devuelve true si el usuario debe entrar al panel de negocio.
  /// Las reglas de Firestore solo permiten estas transiciones, por eso se centraliza aquí.
  /// ADMIN: deja un aviso de bienvenida en el perfil del nuevo dueño. Su app lo muestra
  /// en vivo ("¡Tu hueca fue aprobada!") y lo lleva a su panel sin cerrar sesión.
  Future<void> setBusinessWelcome(String uid, String huecaId, String huecaName) async {
    await _db.collection('users').doc(uid).set({
      'businessWelcome': {
        'huecaId': huecaId,
        'huecaName': huecaName,
        'createdAt': FieldValue.serverTimestamp(),
      },
    }, SetOptions(merge: true));
  }

  /// El dueño ya vio el aviso de bienvenida
  Future<void> clearBusinessWelcome(String uid) async {
    await _db.collection('users').doc(uid).update({'businessWelcome': FieldValue.delete()});
  }

  Future<bool> syncBusinessRole(UserModel user) async {
    if (user.role == 'admin') return false;
    final uid = user.uid;
    final email = user.email.trim().toLowerCase();
    final userRef = _db.collection('users').doc(uid);

    try {
      // 1. ¿Es dueño general de alguna hueca?
      final owned = await _db.collection('huecas').where('ownerId', isEqualTo: uid).limit(1).get();
      if (owned.docs.isNotEmpty) {
        final huecaId = owned.docs.first.id;
        if (user.role != 'business' || user.managedHuecaId != huecaId || user.managedBranchId != null) {
          await userRef.update({
            'role': 'business',
            'managedHuecaId': huecaId,
            'managedBranchId': FieldValue.delete(),
          });
        }
        return true;
      }

      // 2. ¿Tiene una invitación vigente como encargado de sucursal?
      if (email.isNotEmpty) {
        final invRef = _db.collection('branch_invitations').doc(email);
        final inv = await invRef.get();
        final huecaId = inv.data()?['huecaId']?.toString() ?? '';
        if (inv.exists && huecaId.isNotEmpty) {
          final huecaDoc = await _db.collection('huecas').doc(huecaId).get();
          final branches = (huecaDoc.data()?['branches'] as List<dynamic>?) ?? [];
          String? branchId;
          for (final b in branches) {
            if (b is Map && b['managerEmail']?.toString().trim().toLowerCase() == email) {
              branchId = b['id']?.toString();
              break;
            }
          }
          if (huecaDoc.exists && branchId != null) {
            if (user.role != 'business' || user.managedHuecaId != huecaId || user.managedBranchId != branchId) {
              await userRef.update({
                'role': 'business',
                'managedHuecaId': huecaId,
                'managedBranchId': branchId,
              });
            }
            if (inv.data()?['status'] != 'active') {
              await invRef.update({'status': 'active'}).catchError((_) {});
            }
            return true;
          }
        }
      }

      // 3. Asignación hecha por el admin (managedHuecaId) que sigue siendo válida
      if (user.role == 'business' && (user.managedHuecaId ?? '').isNotEmpty) {
        final huecaDoc = await _db.collection('huecas').doc(user.managedHuecaId).get();
        final branches = (huecaDoc.data()?['branches'] as List<dynamic>?) ?? [];
        final stillManager = branches.any((b) =>
            b is Map && b['managerEmail']?.toString().trim().toLowerCase() == email);
        if (huecaDoc.exists && stillManager) return true;
      }

      // 4. Ya no administra nada: vuelve a comensal
      if (user.role == 'business' || user.managedHuecaId != null || user.managedBranchId != null) {
        await userRef.update({
          'role': 'user',
          'managedHuecaId': FieldValue.delete(),
          'managedBranchId': FieldValue.delete(),
        });
      }
    } catch (e) {
      debugPrint('Error sincronizando rol de negocio: $e');
      // Si falla la red, se respeta el rol actual para no bloquear al negocio
      return user.role == 'business';
    }
    return false;
  }

  static const String guestFoodProfileKey = 'guest_food_profile';

  /// Guarda el perfil del quiz. Con sesión va a Firestore (y también deja `preferences.persona`
  /// con el principal, que usan la app v5 y el inicio). Siempre queda una copia local.
  Future<void> saveFoodProfile(UserFoodProfile profile) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(guestFoodProfileKey, profile.toJson());
      await prefs.setString('guest_persona', profile.principal);
      await prefs.setString('last_selected_persona', profile.principal);
      if (profile.sector != null) {
        await prefs.setString('guest_sector', profile.sector!);
        await prefs.setString('last_selected_sector', profile.sector!);
      }
    } catch (_) {}

    final user = _auth.currentUser;
    if (user == null) return;
    await _db.collection('users').doc(user.uid).update({
      'perfilGastronomico': profile.toMap(serverTime: true),
      'preferences.persona': profile.principal,
      if (profile.sector != null) 'preferences.sector': profile.sector,
    });
  }

  /// Perfil del quiz guardado en este teléfono (invitado o última vez que se hizo).
  static Future<UserFoodProfile?> loadLocalFoodProfile() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return UserFoodProfile.fromJson(prefs.getString(guestFoodProfileKey));
    } catch (_) {
      return null;
    }
  }

  Future<void> updatePreferences(Map<String, dynamic> newPrefs) async {
    final user = _auth.currentUser;
    if (user == null) return;
    await _db.collection('users').doc(user.uid).update({
      'preferences': newPrefs
    });
  }

  /// ADMIN: Stream de todos los usuarios (deduplicados por correo)
  Stream<List<UserModel>> streamAllUsers() {
    return _db.collection('users').snapshots().map((snapshot) {
      final Map<String, UserModel> usersByEmail = {};
      for (final doc in snapshot.docs) {
        final user = UserModel.fromFirestore(doc);
        final emailKey = user.email.trim().toLowerCase();
        if (emailKey.isEmpty) {
          usersByEmail[user.uid] = user;
          continue;
        }
        if (!usersByEmail.containsKey(emailKey)) {
          usersByEmail[emailKey] = user;
        } else {
          // Si hay duplicados con el mismo correo: preferir el UID real de Firebase Auth
          final existing = usersByEmail[emailKey]!;
          final existingIsEmailId = existing.uid.contains('@');
          final userIsEmailId = user.uid.contains('@');
          if (existingIsEmailId && !userIsEmailId) {
            usersByEmail[emailKey] = user;
          } else if (!existingIsEmailId && userIsEmailId) {
            // mantener el existente
          } else if (existing.name == 'Usuario' && user.name.isNotEmpty && user.name != 'Usuario') {
            usersByEmail[emailKey] = user;
          }
        }
      }
      return usersByEmail.values.toList();
    });
  }

  /// ADMIN: Obtener todos los usuarios (deduplicados por correo)
  Future<List<UserModel>> getAllUsers() async {
    final snapshot = await _db.collection('users').get();
    final Map<String, UserModel> usersByEmail = {};
    for (final doc in snapshot.docs) {
      final user = UserModel.fromFirestore(doc);
      final emailKey = user.email.trim().toLowerCase();
      if (emailKey.isEmpty) {
        usersByEmail[user.uid] = user;
        continue;
      }
      if (!usersByEmail.containsKey(emailKey)) {
        usersByEmail[emailKey] = user;
      } else {
        final existing = usersByEmail[emailKey]!;
        if (existing.uid.contains('@') && !user.uid.contains('@')) {
          usersByEmail[emailKey] = user;
        } else if (existing.name == 'Usuario' && user.name.isNotEmpty && user.name != 'Usuario') {
          usersByEmail[emailKey] = user;
        }
      }
    }
    return usersByEmail.values.toList();
  }

  /// ADMIN: Cambiar rol de cualquier usuario
  Future<void> updateUserRoleByAdmin(String uid, String newRole) async {
    final updates = <String, dynamic>{'role': newRole};
    if (newRole != 'business') {
      updates['managedHuecaId'] = FieldValue.delete();
      updates['managedBranchId'] = FieldValue.delete();
      // Si deja de ser negocio, desvincular cualquier hueca que tuviese asignada
      try {
        final ownedHuecas = await _db
            .collection('huecas')
            .where('ownerId', isEqualTo: uid)
            .get();
        for (final doc in ownedHuecas.docs) {
          await doc.reference.update({'ownerId': ''});
        }
      } catch (e) {
        debugPrint('Error clearing owned huecas for user $uid: $e');
      }
    }
    await _db.collection('users').doc(uid).set(updates, SetOptions(merge: true));
  }

  /// ADMIN: Asignar o desvincular hueca administrada a un usuario de negocio (Dueño General)
  /// Garantiza la regla 1-a-1: Cada cuenta de negocio solo puede estar asignada a 1 hueca/local.
  Future<void> assignHuecaToBusinessUser(String uid, String? huecaId) async {
    final cleanHuecaId = (huecaId != null && huecaId.trim().isNotEmpty) ? huecaId.trim() : null;

    // Obtener correo del usuario para desvincular de sucursales si tuviese alguna
    String userEmail = '';
    try {
      final uDoc = await _db.collection('users').doc(uid).get();
      userEmail = (uDoc.data()?['email'] ?? '').toString().trim().toLowerCase();
    } catch (_) {}

    // 1. Desvincular al usuario de cualquier otra hueca que tuviese asignada previamente como dueño
    try {
      final prevHuecas = await _db
          .collection('huecas')
          .where('ownerId', isEqualTo: uid)
          .get();
      for (final doc in prevHuecas.docs) {
        if (doc.id != cleanHuecaId) {
          await doc.reference.update({'ownerId': ''});
        }
      }
    } catch (e) {
      debugPrint('Error cleaning previous huecas for user $uid: $e');
    }

    // 2. Desvincular de sucursales si tenía alguna asignada (regla 1-a-1)
    if (userEmail.isNotEmpty) {
      try {
        final allHuecas = await _db.collection('huecas').get();
        for (final doc in allHuecas.docs) {
          final rawBranches = doc.data()['branches'] as List<dynamic>?;
          if (rawBranches != null && rawBranches.isNotEmpty) {
            bool changed = false;
            final updatedBranches = rawBranches.map((b) {
              final bm = Map<String, dynamic>.from(b as Map);
              if (bm['managerEmail']?.toString().trim().toLowerCase() == userEmail) {
                bm.remove('managerEmail');
                changed = true;
              }
              return bm;
            }).toList();
            if (changed) {
              await doc.reference.update({'branches': updatedBranches});
            }
          }
        }
      } catch (_) {}
      // Ya no es encargado de sucursal: anular su invitación
      try {
        await _db.collection('branch_invitations').doc(userEmail).delete();
      } catch (_) {}
    }

    if (cleanHuecaId != null) {
      // 3. Si la nueva hueca tenía otro dueño anterior, desvincular a ese dueño anterior
      try {
        final targetDoc = await _db.collection('huecas').doc(cleanHuecaId).get();
        if (targetDoc.exists) {
          final oldOwnerId = targetDoc.data()?['ownerId'] as String?;
          if (oldOwnerId != null && oldOwnerId.isNotEmpty && oldOwnerId != uid) {
            await _db.collection('users').doc(oldOwnerId).update({
              'managedHuecaId': FieldValue.delete(),
              'managedBranchId': FieldValue.delete(),
            });
          }
        }
      } catch (e) {
        debugPrint('Error unlinking old owner of hueca $cleanHuecaId: $e');
      }

      // 4. Asignar la hueca al usuario
      await _db.collection('huecas').doc(cleanHuecaId).update({'ownerId': uid});
      await _db.collection('users').doc(uid).set({
        'role': 'business',
        'managedHuecaId': cleanHuecaId,
        'managedBranchId': FieldValue.delete(),
      }, SetOptions(merge: true));
    } else {
      // Desvinculación de hueca
      await _db.collection('users').doc(uid).update({
        'managedHuecaId': FieldValue.delete(),
        'managedBranchId': FieldValue.delete(),
      });
    }
  }

  /// ADMIN: Asignar un usuario de negocio a una sucursal específica de una hueca
  /// Respeta la regla de 1-a-1: Si el usuario era dueño de una hueca o encargado de otro local,
  /// se desvinculan las asignaciones previas.
  Future<void> assignBranchToBusinessUser({
    required String uid,
    required String email,
    required String huecaId,
    required String branchId,
  }) async {
    final cleanEmail = email.trim().toLowerCase();

    // 1. Desvincular de cualquier hueca donde sea dueño general
    try {
      final prevHuecas = await _db
          .collection('huecas')
          .where('ownerId', isEqualTo: uid)
          .get();
      for (final doc in prevHuecas.docs) {
        await doc.reference.update({'ownerId': ''});
      }
    } catch (e) {
      debugPrint('Error unlinking previous hueca owner: $e');
    }

    // 2. Desvincular este correo de cualquier otra sucursal y asignar a la sucursal deseada
    try {
      final allHuecas = await _db.collection('huecas').get();
      for (final doc in allHuecas.docs) {
        final data = doc.data();
        final rawBranches = data['branches'] as List<dynamic>?;
        if (rawBranches != null && rawBranches.isNotEmpty) {
          bool changed = false;
          final updatedBranches = rawBranches.map((b) {
            final bm = Map<String, dynamic>.from(b as Map);
            final currentManager = bm['managerEmail']?.toString().trim().toLowerCase();
            if (doc.id == huecaId && bm['id'] == branchId) {
              bm['managerEmail'] = cleanEmail;
              changed = true;
            } else if (currentManager == cleanEmail) {
              bm.remove('managerEmail');
              changed = true;
            }
            return bm;
          }).toList();
          if (changed) {
            await doc.reference.update({'branches': updatedBranches});
          }
        }
      }
    } catch (e) {
      debugPrint('Error assigning branch to user: $e');
    }

    // 3. Registrar la invitación vigente: las reglas de seguridad la usan para dar
    //    permisos de encargado sobre la hueca (se revoca borrándola)
    try {
      final huecaDoc = await _db.collection('huecas').doc(huecaId).get();
      String branchName = '';
      for (final b in (huecaDoc.data()?['branches'] as List<dynamic>?) ?? []) {
        if (b is Map && b['id']?.toString() == branchId) branchName = b['name']?.toString() ?? '';
      }
      await _db.collection('branch_invitations').doc(cleanEmail).set({
        'email': cleanEmail,
        'huecaId': huecaId,
        'huecaName': huecaDoc.data()?['name']?.toString() ?? '',
        'branchId': branchId,
        'branchName': branchName,
        'status': 'active',
        'invitedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('Error registrando invitación de encargado: $e');
    }

    // 4. Actualizar documento del usuario
    await _db.collection('users').doc(uid).set({
      'role': 'business',
      'managedHuecaId': huecaId,
      'managedBranchId': branchId,
    }, SetOptions(merge: true));
  }

  /// ADMIN: Desvincular completamente una cuenta de negocio de cualquier hueca y sucursal
  Future<void> unassignBusinessUser(String uid, String email) async {
    final cleanEmail = email.trim().toLowerCase();

    // 1. Quitar dueño general
    try {
      final prevHuecas = await _db
          .collection('huecas')
          .where('ownerId', isEqualTo: uid)
          .get();
      for (final doc in prevHuecas.docs) {
        await doc.reference.update({'ownerId': ''});
      }
    } catch (_) {}

    // 2. Quitar de cualquier sucursal
    try {
      final allHuecas = await _db.collection('huecas').get();
      for (final doc in allHuecas.docs) {
        final rawBranches = doc.data()['branches'] as List<dynamic>?;
        if (rawBranches != null && rawBranches.isNotEmpty) {
          bool changed = false;
          final updatedBranches = rawBranches.map((b) {
            final bm = Map<String, dynamic>.from(b as Map);
            if (bm['managerEmail']?.toString().trim().toLowerCase() == cleanEmail) {
              bm.remove('managerEmail');
              changed = true;
            }
            return bm;
          }).toList();
          if (changed) {
            await doc.reference.update({'branches': updatedBranches});
          }
        }
      }
    } catch (_) {}

    // 3. Anular invitación de encargado
    if (cleanEmail.isNotEmpty) {
      try {
        await _db.collection('branch_invitations').doc(cleanEmail).delete();
      } catch (_) {}
    }

    // 4. Limpiar documento de usuario
    await _db.collection('users').doc(uid).update({
      'managedHuecaId': FieldValue.delete(),
      'managedBranchId': FieldValue.delete(),
    });
  }

  /// ADMIN: Eliminar completamente una cuenta de usuario del sistema
  /// REGLA ESTRICTA: La hueca o sucursal asociada NUNCA se elimina. Solo se
  /// desvincula y queda en estado sin administrador para futura reasignación.
  Future<void> deleteUser(String uid, {String? email}) async {
    final cleanEmail = (email ?? '').trim().toLowerCase();

    // 1. Desvincular de huecas generales donde sea ownerId
    try {
      final prevHuecas = await _db
          .collection('huecas')
          .where('ownerId', isEqualTo: uid)
          .get();
      for (final doc in prevHuecas.docs) {
        await doc.reference.update({'ownerId': ''});
      }
    } catch (e) {
      debugPrint('Aviso desvinculando ownerId en deleteUser: $e');
    }

    // 2. Desvincular de sucursales donde su email sea managerEmail
    if (cleanEmail.isNotEmpty) {
      try {
        final allHuecas = await _db.collection('huecas').get();
        for (final doc in allHuecas.docs) {
          final rawBranches = doc.data()['branches'] as List<dynamic>?;
          if (rawBranches != null && rawBranches.isNotEmpty) {
            bool changed = false;
            final updatedBranches = rawBranches.map((b) {
              final bm = Map<String, dynamic>.from(b as Map);
              if (bm['managerEmail']?.toString().trim().toLowerCase() == cleanEmail) {
                bm.remove('managerEmail');
                changed = true;
              }
              return bm;
            }).toList();
            if (changed) {
              await doc.reference.update({'branches': updatedBranches});
            }
          }
        }
      } catch (e) {
        debugPrint('Aviso desvinculando managerEmail en deleteUser: $e');
      }

      // 3. Eliminar invitaciones de sucursal pendientes para este correo
      try {
        await _db.collection('branch_invitations').doc(cleanEmail).delete();
      } catch (_) {}
    }

    // 4. Eliminar subcolecciones privadas (Firestore no las borra junto con el documento)
    for (final sub in ['sector_albums', 'custom_tours', 'blocked_users']) {
      try {
        final snap = await _db.collection('users').doc(uid).collection(sub).get();
        for (final doc in snap.docs) {
          await doc.reference.delete();
        }
      } catch (e) {
        debugPrint('Aviso eliminando $sub en deleteUser: $e');
      }
    }

    // 5. Eliminar documento del usuario en Firestore
    await _db.collection('users').doc(uid).delete();
  }

  /// ADMIN: Crear o actualizar cuenta de usuario con rol 'business' desde el panel de admin o aprobación de solicitud.
  /// Si el correo ya pertenece a un usuario registrado (ej. ingresó con Google o creó cuenta como comensal),
  /// se le asigna el rol de negocio conservando su historial de comensal (favoritos, álbumes, etc.),
  /// sin provocar error de correo duplicado.
  /// Si es una cuenta nueva, genera una clave temporal segura y envía el correo para definir contraseña.
  Future<UserModel> createBusinessAccount({
    required String name,
    required String email,
    String? password,
    String? assignedHuecaId,
    String? assignedBranchId,
    String? preferredUid,
  }) async {
    final cleanEmail = email.trim().toLowerCase();

    // 1. Verificar si ya existe un usuario en Firestore con este UID o email
    String? targetUid = (preferredUid != null && preferredUid.isNotEmpty && !preferredUid.startsWith('anon_'))
        ? preferredUid
        : null;

    if (targetUid != null) {
      final docCheck = await _db.collection('users').doc(targetUid).get();
      if (!docCheck.exists) {
        targetUid = null;
      }
    }

    if (targetUid == null) {
      // Buscar por email exacto (minúsculas)
      final snap = await _db
          .collection('users')
          .where('email', isEqualTo: cleanEmail)
          .limit(1)
          .get();

      if (snap.docs.isNotEmpty) {
        targetUid = snap.docs.first.id;
      } else {
        // Búsqueda case-insensitive por si se guardó con mayúsculas
        try {
          final allUsers = await _db.collection('users').get();
          for (final doc in allUsers.docs) {
            final userEmail = doc.data()['email']?.toString().trim().toLowerCase();
            if (userEmail == cleanEmail) {
              targetUid = doc.id;
              break;
            }
          }
        } catch (_) {}
      }
    }

    // 2. Si ya existe el usuario: se convierte en business conservando su perfil de comensal
    //    (favoritos, sellos, álbumes y preferencias), porque también sigue usando la app normal
    if (targetUid != null) {
      final updatedData = <String, dynamic>{
        'uid': targetUid,
        'email': cleanEmail,
        'role': 'business',
      };

      if (assignedHuecaId != null && assignedHuecaId.trim().isNotEmpty) {
        updatedData['managedHuecaId'] = assignedHuecaId.trim();
        if (assignedBranchId != null && assignedBranchId.trim().isNotEmpty) {
          updatedData['managedBranchId'] = assignedBranchId.trim();
        } else {
          updatedData['managedBranchId'] = FieldValue.delete();
        }
      }

      await _db.collection('users').doc(targetUid).set(updatedData, SetOptions(merge: true));

      if (assignedHuecaId != null && assignedHuecaId.trim().isNotEmpty) {
        if (assignedBranchId != null && assignedBranchId.trim().isNotEmpty) {
          await assignBranchToBusinessUser(
            uid: targetUid,
            email: cleanEmail,
            huecaId: assignedHuecaId.trim(),
            branchId: assignedBranchId.trim(),
          );
        } else {
          await assignHuecaToBusinessUser(targetUid, assignedHuecaId.trim());
        }
      }

      // Enviar correo de restablecimiento/definición de contraseña por si acaso
      try {
        await _auth.setLanguageCode('es');
        await _auth.sendPasswordResetEmail(email: cleanEmail);
      } catch (e) {
        debugPrint('Aviso: No se pudo enviar el correo de definición de contraseña: $e');
      }

      final docSnap = await _db.collection('users').doc(targetUid).get();
      return UserModel.fromFirestore(docSnap);
    }

    // 3. Si NO existe el usuario: Crear nueva cuenta en Firebase Auth con app secundaria
    final tempAppName = 'AdminUserCreator_${DateTime.now().millisecondsSinceEpoch}';
    FirebaseApp? tempApp;
    UserCredential? cred;

    final initialPassword = (password != null && password.trim().isNotEmpty)
        ? password.trim()
        : 'HueQuito_${DateTime.now().millisecondsSinceEpoch}_${DateTime.now().microsecond}!Aa9';

    try {
      tempApp = await Firebase.initializeApp(
        name: tempAppName,
        options: Firebase.app().options,
      );

      final tempAuth = FirebaseAuth.instanceFor(app: tempApp);
      cred = await tempAuth.createUserWithEmailAndPassword(
        email: cleanEmail,
        password: initialPassword,
      );

      await cred.user?.updateDisplayName(name.trim());
    } on FirebaseAuthException catch (e) {
      if (e.code == 'email-already-in-use') {
        // En caso de que exista en Auth pero no en Firestore con ese email:
        final existingByEmail = await _db.collection('users').where('email', isEqualTo: cleanEmail).limit(1).get();
        if (existingByEmail.docs.isNotEmpty) {
          return await createBusinessAccount(
            name: name,
            email: email,
            preferredUid: existingByEmail.docs.first.id,
            assignedHuecaId: assignedHuecaId,
            assignedBranchId: assignedBranchId,
          );
        }
      }
      rethrow;
    } finally {
      if (tempApp != null) {
        await tempApp.delete();
      }
    }

    final newUid = cred.user!.uid;

    final userData = <String, dynamic>{
      'uid': newUid,
      'name': name.trim(),
      'email': cleanEmail,
      'role': 'business',
      'profilePicUrl': 'https://ui-avatars.com/api/?name=${Uri.encodeComponent(name.trim())}&background=0F172A&color=ffffff',
      'gamification': {'totalStamps': 0, 'level': 1, 'title': 'Dueño de Negocio'},
      'preferences': {'favoriteDishes': [], 'dietaryRestrictions': []},
      'favoriteHuecas': [],
      'subscribedHuecas': [],
      'createdAt': FieldValue.serverTimestamp(),
    };

    if (assignedHuecaId != null && assignedHuecaId.trim().isNotEmpty) {
      userData['managedHuecaId'] = assignedHuecaId.trim();
      if (assignedBranchId != null && assignedBranchId.trim().isNotEmpty) {
        userData['managedBranchId'] = assignedBranchId.trim();
      }
    }

    await _db.collection('users').doc(newUid).set(userData);

    if (assignedHuecaId != null && assignedHuecaId.trim().isNotEmpty) {
      if (assignedBranchId != null && assignedBranchId.trim().isNotEmpty) {
        await assignBranchToBusinessUser(
          uid: newUid,
          email: cleanEmail,
          huecaId: assignedHuecaId.trim(),
          branchId: assignedBranchId.trim(),
        );
      } else {
        await assignHuecaToBusinessUser(newUid, assignedHuecaId.trim());
      }
    }

    // Enviar correo para que el dueño/encargado defina su propia contraseña
    try {
      await _auth.setLanguageCode('es');
      await _auth.sendPasswordResetEmail(email: cleanEmail);
    } catch (e) {
      debugPrint('Aviso: No se pudo enviar el correo de definición de contraseña: $e');
    }

    final docSnap = await _db.collection('users').doc(newUid).get();
    return UserModel.fromFirestore(docSnap);
  }

  /// Obtiene la gamificación almacenada localmente para usuarios en modo invitado
  static Future<Map<String, dynamic>> getGuestGamification() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final str = prefs.getString('guest_gamification');
      if (str != null && str.isNotEmpty) {
        return Map<String, dynamic>.from(jsonDecode(str));
      }
    } catch (_) {}
    return {
      'points': 0,
      'totalStamps': 0,
      'level': 1,
      'title': 'Explorador',
      'huecaStamps': <String, dynamic>{},
      'collectedStickers': <dynamic>[],
    };
  }

  /// Guarda la gamificación del usuario invitado en SharedPreferences
  static Future<void> saveGuestGamification(Map<String, dynamic> gamification) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('guest_gamification', jsonEncode(gamification));
    } catch (_) {}
  }

  /// Si un usuario invitado inicia sesión o se registra, migra automáticamente sus sellos y cromos locales a su cuenta en la nube
  Future<void> migrateGuestDataToUser(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final docRef = _db.collection('users').doc(uid);
      final doc = await docRef.get();
      if (!doc.exists) return;
      final userData = doc.data() ?? {};

      // 1-3. Sellos y cromos del invitado (si los hay); el quiz y los tours se migran aunque no haya sellos
      final str = prefs.getString('guest_gamification');
      if (str != null && str.isNotEmpty) {
        final guestData = Map<String, dynamic>.from(jsonDecode(str));
        final userGamification = Map<String, dynamic>.from(userData['gamification'] ?? {});

        // 1. Los sellos los pasa el servidor; lo guardado en el teléfono no cuenta como prueba.
        //    Si falla, los datos del invitado se conservan para reintentar en el próximo inicio.
        await LoyaltyService.migrateGuestStamps();

        // 2. Fusionar cromos secretos
        final guestStickers = List<dynamic>.from(guestData['collectedStickers'] ?? []);
        final userStickers = Set<dynamic>.from(userGamification['collectedStickers'] ?? []);
        userStickers.addAll(guestStickers);

        // 3. Puntos de cromos (10 por sello ya los sumó el servidor)
        final guestPoints = (guestData['points'] as num?)?.toInt() ?? 0;
        final guestTotalStamps = (guestData['totalStamps'] as num?)?.toInt() ?? 0;
        final stickerPoints = guestPoints - guestTotalStamps * 10;

        await docRef.update({
          'gamification.collectedStickers': userStickers.toList(),
          if (stickerPoints > 0) 'gamification.points': FieldValue.increment(stickerPoints),
        });
        await prefs.remove('guest_gamification');
      }

      // 4 y 5. Perfil gastronómico y sector del quiz: se actualizan campo por campo
      // para que el sector no pise la persona (antes se reescribía 'preferences' completo).
      // Solo se copian si la cuenta aún no tiene los suyos.
      final userPrefs = userData['preferences'] is Map ? userData['preferences'] as Map : const {};
      final prefUpdates = <String, dynamic>{};
      final guestPersona = prefs.getString('guest_persona') ?? prefs.getString('last_selected_persona');
      if (guestPersona != null && guestPersona.isNotEmpty && (userPrefs['persona']?.toString() ?? '').isEmpty) {
        prefUpdates['preferences.persona'] = guestPersona;
        await prefs.setString('last_selected_persona', guestPersona);
      }
      final guestSector = prefs.getString('guest_sector') ?? prefs.getString('last_selected_sector');
      if (guestSector != null && guestSector.isNotEmpty && (userPrefs['sector']?.toString() ?? '').isEmpty) {
        prefUpdates['preferences.sector'] = guestSector;
        await prefs.setString('last_selected_sector', guestSector);
      }
      // Perfil del quiz nuevo: se sube solo si la cuenta todavía no tiene uno
      final guestProfile = UserFoodProfile.fromJson(prefs.getString(guestFoodProfileKey));
      if (guestProfile != null && userData['perfilGastronomico'] == null) {
        prefUpdates['perfilGastronomico'] = guestProfile.toMap(serverTime: true);
      }
      if (prefUpdates.isNotEmpty) {
        await docRef.update(prefUpdates);
      }

      // 6. Migrar tours personalizados creados como invitado (no los de otras cuentas del teléfono)
      final guestToursStr = prefs.getString('guest_custom_tours');
      if (guestToursStr != null && guestToursStr.isNotEmpty) {
        final List<dynamic> guestTours = jsonDecode(guestToursStr);
        final batch = _db.batch();
        for (var t in guestTours) {
          if (t is Map && RouteRepository.isGuestTour(t)) {
            final tourMap = Map<String, dynamic>.from(t);
            final tourId = tourMap['id']?.toString() ?? _db.collection('users').doc(uid).collection('custom_tours').doc().id;
            tourMap['id'] = tourId;
            tourMap['creatorId'] = uid;
            final tourDoc = _db.collection('users').doc(uid).collection('custom_tours').doc(tourId);
            batch.set(tourDoc, tourMap, SetOptions(merge: true));
          }
        }
        await batch.commit();
        await prefs.remove('guest_custom_tours');
      }
    } catch (e) {
      debugPrint('Error migrating guest data: $e');
    }
  }

  /// Sellos que se ganan al completar todos los cromos de una zona
  /// (los entrega la función reclamarPremioZona, ver LoyaltyService).
  static const int zonePrizeStamps = 5;

}
