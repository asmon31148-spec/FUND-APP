/// Immutable domain model for the signed-in user's profile.
class UserProfile {
  const UserProfile({
    required this.id,
    required this.email,
    required this.displayName,
    this.avatarUrl,
    this.isLocalPreview = false,
  });

  final String id;
  final String email;
  final String displayName;
  final String? avatarUrl;
  final bool isLocalPreview;

  bool get hasDisplayName => displayName.trim().isNotEmpty;

  UserProfile copyWith({
    String? id,
    String? email,
    String? displayName,
    String? avatarUrl,
    bool clearAvatar = false,
    bool? isLocalPreview,
  }) {
    return UserProfile(
      id: id ?? this.id,
      email: email ?? this.email,
      displayName: displayName ?? this.displayName,
      avatarUrl: clearAvatar ? null : (avatarUrl ?? this.avatarUrl),
      isLocalPreview: isLocalPreview ?? this.isLocalPreview,
    );
  }
}
