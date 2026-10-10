import 'package:flutter/material.dart';

class BrandCatIcon extends StatelessWidget {
  const BrandCatIcon({super.key, this.size = 32});

  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
        'assets/brand_cat.png',
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, __, ___) => const Icon(Icons.pets_rounded),
        semanticLabel: 'Logo kucing Hallo.Kafein',
      );
}
