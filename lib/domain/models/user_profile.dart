/// Immutable domain model for the signed-in user's profile.
class UserProfile {
  const UserProfile({
    required this.id,
    required this.email,
    required this.displayName,
    this.isLocalPreview = false,
  });

  final String id;
  final String email;
  final String displayName;
  final bool isLocalPreview;

  bool get hasDisplayName => displayName.trim().isNotEmpty;

  UserProfile copyWith({
    String? id,
    String? email,
    String? displayName,
    bool? isLocalPreview,
  }) {
    return UserProfile(
      id: id ?? this.id,
      email: email ?? this.email,
      displayName: displayName ?? this.displayName,
      isLocalPreview: isLocalPreview ?? this.isLocalPreview,
    );
  }
}
