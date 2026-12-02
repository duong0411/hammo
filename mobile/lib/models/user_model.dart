class UserModel {
  final int id;
  final String name;
  final String email;
  final String phone;
  final String chipId;

  const UserModel({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    required this.chipId,
  });

  factory UserModel.fromJson(Map<String, dynamic> j) => UserModel(
        id: (j['id'] as num?)?.toInt() ?? 0,
        name: j['name']?.toString() ?? '',
        email: j['email']?.toString() ?? '',
        phone: j['phone']?.toString() ?? '',
        chipId: (j['chipId']?.toString().trim().isNotEmpty ?? false)
            ? j['chipId'].toString().trim()
            : 'hammo',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'email': email,
        'phone': phone,
        'chipId': chipId,
      };

  UserModel copyWith({
    String? name,
    String? phone,
    String? chipId,
  }) =>
      UserModel(
        id: id,
        name: name ?? this.name,
        email: email,
        phone: phone ?? this.phone,
        chipId: chipId ?? this.chipId,
      );
}
