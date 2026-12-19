class EmsiCampus {
  final String id;
  final String city;
  final String name;
  final String address;
  final String phone;
  final String email;
  final double latitude;
  final double longitude;

  const EmsiCampus({
    required this.id,
    required this.city,
    required this.name,
    required this.address,
    required this.phone,
    required this.email,
    required this.latitude,
    required this.longitude,
  });

  static const List<EmsiCampus> all = [
    // ==================== CASABLANCA (7) ====================
    EmsiCampus(
      id: 'casa_maarif',
      city: 'Casablanca',
      name: 'Casablanca Maârif',
      address: '217, bd Bir Anzarane',
      phone: '0522 99 23 23',
      email: 'info.casa@emsi.ma',
      latitude: 33.5898,
      longitude: -7.6324,
    ),
    EmsiCampus(
      id: 'casa_centre_1',
      city: 'Casablanca',
      name: 'Casablanca Centre 1',
      address: '105, rue Al Bakri',
      phone: '0522 54 31 70',
      email: 'info.casa@emsi.ma',
      latitude: 33.5912,
      longitude: -7.6048,
    ),
    EmsiCampus(
      id: 'casa_centre_2',
      city: 'Casablanca',
      name: 'Casablanca Centre 2',
      address: '135, rue Al Bakri',
      phone: '0522 30 49 38',
      email: 'info.casa@emsi.ma',
      latitude: 33.5906,
      longitude: -7.6054,
    ),
    EmsiCampus(
      id: 'casa_orangers',
      city: 'Casablanca',
      name: 'Casablanca Les Orangers',
      address: 'Lotissement Al Khawarismi',
      phone: '0522 89 42 87',
      email: 'info.casa@emsi.ma',
      latitude: 33.5419,
      longitude: -7.6736,
    ),
    EmsiCampus(
      id: 'casa_roudani',
      city: 'Casablanca',
      name: 'Casablanca Roudani',
      address: 'Quartier Maârif, 380, bd Brahim Roudani',
      phone: '0522 64 66 00',
      email: 'info.casa@emsi.ma',
      latitude: 33.5847,
      longitude: -7.6295,
    ),
    EmsiCampus(
      id: 'casa_moulay_youssef',
      city: 'Casablanca',
      name: 'Casablanca Moulay Youssef',
      address: '7 Abou Youssef El Kindy',
      phone: '0522 64 65 66',
      email: 'info.casa@emsi.ma',
      latitude: 33.5916,
      longitude: -7.6261,
    ),
    EmsiCampus(
      id: 'casa_anfa',
      city: 'Casablanca',
      name: 'Casa Anfa',
      address: "Angle Bd de l'Aéropostale et Bd Oued Oum Rabia",
      phone: '06 66 88 35 38',
      email: 'info.casa@emsi.ma',
      latitude: 33.5620,
      longitude: -7.6580,
    ),

    // ==================== RABAT (7) ====================
    EmsiCampus(
      id: 'rabat_agdal_1',
      city: 'Rabat',
      name: 'Rabat Agdal 1',
      address: 'Imm 52, Av. Omar Ben Khattab',
      phone: '0537 77 72 77',
      email: 'info.rabat@emsi.ma',
      latitude: 33.9982,
      longitude: -6.8498,
    ),
    EmsiCampus(
      id: 'rabat_agdal_2',
      city: 'Rabat',
      name: 'Rabat Agdal 2',
      address: 'Angle Oqbah',
      phone: '0537 77 74 77',
      email: 'info.rabat@emsi.ma',
      latitude: 33.9970,
      longitude: -6.8465,
    ),
    EmsiCampus(
      id: 'rabat_souissi',
      city: 'Rabat',
      name: 'Rabat Souissi',
      address: 'Angle rues Zerhoun, Ejoukak & Ait Brahim Souissi',
      phone: '0537 75 57 58',
      email: 'info.rabat@emsi.ma',
      latitude: 33.9775,
      longitude: -6.8295,
    ),
    EmsiCampus(
      id: 'rabat_centre_1',
      city: 'Rabat',
      name: 'Rabat Centre 1',
      address: '49, rue Patrice Lumumba',
      phone: '0537 76 40 50',
      email: 'info.rabat@emsi.ma',
      latitude: 34.0181,
      longitude: -6.8325,
    ),
    EmsiCampus(
      id: 'rabat_centre_2',
      city: 'Rabat',
      name: 'Rabat Centre 2',
      address: 'Rue Moulay Abdalhafid, Hassan',
      phone: '0537 66 10 20',
      email: 'info.rabat@emsi.ma',
      latitude: 34.0195,
      longitude: -6.8260,
    ),
    EmsiCampus(
      id: 'rabat_bouregreg',
      city: 'Rabat',
      name: 'Rabat Bouregreg',
      address: '13 bis, rue Abdelmoumen',
      phone: '0537 26 36 36',
      email: 'info.rabat@emsi.ma',
      latitude: 34.0205,
      longitude: -6.8240,
    ),
    EmsiCampus(
      id: 'rabat_hassan',
      city: 'Rabat',
      name: 'Rabat Hassan',
      address: 'Angle Av. Abou Inane et rue Haj Mohamed Rifai',
      phone: '0537 66 58 58',
      email: 'info.rabat@emsi.ma',
      latitude: 34.0170,
      longitude: -6.8290,
    ),

    // ==================== MARRAKECH (2) ====================
    EmsiCampus(
      id: 'marrakech_centre',
      city: 'Marrakech',
      name: 'Marrakech Centre',
      address: '05, Lot Bouizgaren, Route de Safi',
      phone: '0524 42 22 22',
      email: 'info.marrakech@emsi.ma',
      latitude: 31.6539,
      longitude: -8.0218,
    ),
    EmsiCampus(
      id: 'marrakech_gueliz',
      city: 'Marrakech',
      name: 'Marrakech Guéliz',
      address: 'Angle Av. Hassan 2 et rue Yougoslavie',
      phone: '0524 42 36 73',
      email: 'info.marrakech@emsi.ma',
      latitude: 31.6345,
      longitude: -8.0102,
    ),

    // ==================== TANGER (1) ====================
    EmsiCampus(
      id: 'tanger',
      city: 'Tanger',
      name: 'Tanger',
      address: 'Angle rue Omar Ibn Abdelaziz & rue Sejelmassa',
      phone: '0539 94 03 08',
      email: 'info.tanger@emsi.ma',
      latitude: 35.7673,
      longitude: -5.8030,
    ),

    // ==================== FÈS (1) ====================
    EmsiCampus(
      id: 'fes',
      city: 'Fès',
      name: 'Fès',
      address: '5, Av. Lalla Aicha, champs de course',
      phone: '0535 97 55 55',
      email: 'info.fes@emsi.ma',
      latitude: 34.0331,
      longitude: -5.0003,
    ),
  ];
}
