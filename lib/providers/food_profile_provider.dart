import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hue_quito/models/user_food_profile.dart';
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/repositories/user_repository.dart';
import 'package:hue_quito/services/hueca_recommender.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Perfil gastronómico vigente: el de la cuenta o, para invitados, el guardado en el teléfono.
/// Quien hizo el quiz viejo tiene solo `persona`: se arma un perfil con eso.
final foodProfileProvider = FutureProvider<UserFoodProfile?>((ref) async {
  final user = await ref.watch(currentUserProvider.future);
  final fromAccount = user?.effectiveFoodProfile;
  if (fromAccount != null) return fromAccount;

  final local = await UserRepository.loadLocalFoodProfile();
  if (local != null) return local;

  try {
    final prefs = await SharedPreferences.getInstance();
    final persona = prefs.getString('guest_persona') ?? prefs.getString('last_selected_persona');
    if (persona != null && persona.isNotEmpty) {
      return UserFoodProfile.fromLegacyPersona(
        persona,
        sector: prefs.getString('guest_sector') ?? prefs.getString('last_selected_sector'),
      );
    }
  } catch (_) {}
  return null;
});

/// Las 5 huecas que mejor encajan con el perfil actual ("Para ti").
final forYouProvider = FutureProvider<List<HuecaRecommendation>>((ref) async {
  final profile = await ref.watch(foodProfileProvider.future);
  if (profile == null) return const [];
  final huecas = await ref.watch(huecasProvider.future);
  return HuecaRecommender.recommend(profile, huecas);
});
