import 'package:flutter/material.dart';

import 'pos_models.dart';

const demoProducts = <Product>[
  Product(
    id: 'aren-latte',
    name: 'Kopi Susu Gula Aren',
    category: 'Kopi susu',
    description: 'Espresso, susu segar, gula aren',
    price: 28000,
    accent: 0xffb8865a,
    featured: true,
    modifierGroups: [
      ModifierGroup(
        id: 'temperature',
        title: 'Sajikan',
        required: true,
        options: [
          ModifierOption(id: 'iced', name: 'Dingin'),
          ModifierOption(id: 'hot', name: 'Panas'),
        ],
      ),
      ModifierGroup(
        id: 'milk',
        title: 'Susu',
        required: true,
        options: [
          ModifierOption(id: 'fresh-milk', name: 'Susu segar'),
          ModifierOption(
            id: 'oat-milk',
            name: 'Oat milk',
            priceAdjustment: 8000,
          ),
        ],
      ),
      ModifierGroup(
        id: 'sweetness',
        title: 'Tingkat gula',
        options: [
          ModifierOption(id: 'normal', name: 'Normal'),
          ModifierOption(id: 'less-sugar', name: 'Less sugar'),
          ModifierOption(id: 'no-sugar', name: 'Tanpa gula'),
        ],
      ),
      ModifierGroup(
        id: 'extras',
        title: 'Tambahan',
        maxSelections: 2,
        options: [
          ModifierOption(
            id: 'extra-shot',
            name: 'Extra shot',
            priceAdjustment: 9000,
          ),
          ModifierOption(
            id: 'vanilla',
            name: 'Vanilla',
            priceAdjustment: 5000,
          ),
        ],
      ),
    ],
  ),
  Product(
    id: 'cappuccino',
    name: 'Cappuccino',
    category: 'Kopi susu',
    description: 'Double espresso & silky milk',
    price: 32000,
    accent: 0xffc5a17d,
    modifierGroups: [
      ModifierGroup(
        id: 'temperature',
        title: 'Sajikan',
        required: true,
        options: [
          ModifierOption(id: 'hot', name: 'Panas'),
          ModifierOption(id: 'iced', name: 'Dingin'),
        ],
      ),
      ModifierGroup(
        id: 'extras',
        title: 'Tambahan',
        maxSelections: 2,
        options: [
          ModifierOption(
            id: 'extra-shot',
            name: 'Extra shot',
            priceAdjustment: 9000,
          ),
          ModifierOption(
            id: 'oat-milk',
            name: 'Oat milk',
            priceAdjustment: 8000,
          ),
        ],
      ),
    ],
  ),
  Product(
    id: 'butterscotch-sea-salt',
    name: 'Butterscotch Sea Salt',
    category: 'Kopi susu',
    description: 'Espresso, butterscotch, sea salt',
    price: 34000,
    accent: 0xffcfad76,
    modifierGroups: [
      ModifierGroup(
        id: 'temperature',
        title: 'Sajikan',
        required: true,
        options: [
          ModifierOption(id: 'iced', name: 'Dingin'),
          ModifierOption(id: 'hot', name: 'Panas'),
        ],
      ),
      ModifierGroup(
        id: 'extras',
        title: 'Tambahan',
        maxSelections: 2,
        options: [
          ModifierOption(
            id: 'extra-shot',
            name: 'Extra shot',
            priceAdjustment: 9000,
          ),
          ModifierOption(
            id: 'oat-milk',
            name: 'Oat milk',
            priceAdjustment: 8000,
          ),
        ],
      ),
    ],
  ),
  Product(
    id: 'americano',
    name: 'Americano',
    category: 'Espresso',
    description: 'Double espresso, clean finish',
    price: 24000,
    accent: 0xff88654e,
    modifierGroups: [
      ModifierGroup(
        id: 'temperature',
        title: 'Sajikan',
        required: true,
        options: [
          ModifierOption(id: 'hot', name: 'Panas'),
          ModifierOption(id: 'iced', name: 'Dingin'),
        ],
      ),
      ModifierGroup(
        id: 'extras',
        title: 'Tambahan',
        maxSelections: 1,
        options: [
          ModifierOption(
            id: 'extra-shot',
            name: 'Extra shot',
            priceAdjustment: 9000,
          ),
        ],
      ),
    ],
  ),
  Product(
    id: 'matcha-cloud',
    name: 'Matcha Cloud',
    category: 'Non-kopi',
    description: 'Uji matcha, susu, vanilla cream',
    price: 35000,
    accent: 0xff91a67b,
    modifierGroups: [
      ModifierGroup(
        id: 'temperature',
        title: 'Sajikan',
        required: true,
        options: [
          ModifierOption(id: 'iced', name: 'Dingin'),
          ModifierOption(id: 'hot', name: 'Panas'),
        ],
      ),
      ModifierGroup(
        id: 'milk',
        title: 'Susu',
        required: true,
        options: [
          ModifierOption(id: 'fresh-milk', name: 'Susu segar'),
          ModifierOption(
            id: 'oat-milk',
            name: 'Oat milk',
            priceAdjustment: 8000,
          ),
        ],
      ),
    ],
  ),
  Product(
    id: 'chocolate-sea-salt',
    name: 'Chocolate Sea Salt',
    category: 'Non-kopi',
    description: 'Dark chocolate, sea salt cream',
    price: 33000,
    accent: 0xff76564d,
    modifierGroups: [
      ModifierGroup(
        id: 'temperature',
        title: 'Sajikan',
        required: true,
        options: [
          ModifierOption(id: 'iced', name: 'Dingin'),
          ModifierOption(id: 'hot', name: 'Panas'),
        ],
      ),
      ModifierGroup(
        id: 'milk',
        title: 'Susu',
        required: true,
        options: [
          ModifierOption(id: 'fresh-milk', name: 'Susu segar'),
          ModifierOption(
            id: 'oat-milk',
            name: 'Oat milk',
            priceAdjustment: 8000,
          ),
        ],
      ),
    ],
  ),
  Product(
    id: 'espresso-tonic',
    name: 'Espresso Tonic',
    category: 'Segar',
    description: 'Citrus tonic, double shot',
    price: 31000,
    accent: 0xffd2a66f,
    modifierGroups: [
      ModifierGroup(
        id: 'extras',
        title: 'Tambahan',
        maxSelections: 1,
        options: [
          ModifierOption(
            id: 'extra-shot',
            name: 'Extra shot',
            priceAdjustment: 9000,
          ),
          ModifierOption(id: 'lemon', name: 'Lemon', priceAdjustment: 4000),
        ],
      ),
    ],
  ),
  Product(
    id: 'filter-of-the-day',
    name: 'Filter of the Day',
    category: 'Espresso',
    description: 'Single origin, diseduh perlahan',
    price: 36000,
    accent: 0xffa47452,
    stockLabel: 'Segera habis',
    modifierGroups: [
      ModifierGroup(
        id: 'temperature',
        title: 'Sajikan',
        required: true,
        options: [
          ModifierOption(id: 'hot', name: 'Panas'),
          ModifierOption(id: 'iced', name: 'Dingin'),
        ],
      ),
    ],
  ),
  Product(
    id: 'strawberry-matcha',
    name: 'Strawberry Matcha',
    category: 'Non-kopi',
    description: 'Matcha, strawberry, fresh milk',
    price: 38000,
    accent: 0xffbd817d,
    available: false,
    stockLabel: 'Habis hari ini',
    modifierGroups: [],
  ),
];

const demoCategories = <String>[
  'Semua menu',
  'Kopi susu',
  'Espresso',
  'Non-kopi',
  'Segar',
];

final class MenuArtwork extends StatelessWidget {
  const MenuArtwork({super.key, required this.product, this.compact = false});

  final Product product;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final color = Color(product.accent);
    return Container(
      height: compact ? 74 : 130,
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Color.alphaBlend(
            color.withValues(alpha: .11), const Color(0xfff2f1ec)),
        borderRadius: BorderRadius.zero,
      ),
      child: Stack(
        children: [
          Positioned(
            right: compact ? -12 : -4,
            top: compact ? -20 : -27,
            child: Container(
              width: compact ? 92 : 150,
              height: compact ? 92 : 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border:
                    Border.all(color: color.withValues(alpha: .14), width: 1),
              ),
            ),
          ),
          Positioned(
            right: compact ? 9 : 25,
            top: compact ? 7 : 9,
            child: _DrinkIllustration(color: color, size: compact ? 60 : 108),
          ),
          Positioned(
            left: compact ? 10 : 15,
            bottom: compact ? 9 : 13,
            child: Text(
              product.category.toUpperCase(),
              style: TextStyle(
                fontSize: compact ? 8 : 9,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.1,
                color: const Color(0xff5f675e).withValues(alpha: .72),
              ),
            ),
          ),
          if (product.stockLabel == 'Segera habis')
            Positioned(
              top: 8,
              left: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xfffff3dd),
                  borderRadius: BorderRadius.zero,
                ),
                child: const Text(
                  'SEDIKIT',
                  style: TextStyle(fontSize: 8, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          if (!product.available)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.white.withValues(alpha: .53),
                child: const Center(
                  child: Text(
                    'HABIS',
                    style: TextStyle(
                      letterSpacing: 1.5,
                      fontWeight: FontWeight.w900,
                      color: Color(0xff62675f),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DrinkIllustration extends StatelessWidget {
  const _DrinkIllustration({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: size * .88,
            height: size * .88,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: .45),
              border: Border.all(
                  color: Colors.white.withValues(alpha: .85), width: 2),
            ),
          ),
          Container(
            width: size * .67,
            height: size * .67,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: .38),
              border: Border.all(color: color.withValues(alpha: .66), width: 2),
            ),
          ),
          Container(
            width: size * .43,
            height: size * .43,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  color.withValues(alpha: .45),
                  color.withValues(alpha: .9)
                ],
              ),
            ),
          ),
          Container(
            width: size * .15,
            height: size * .15,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Color(0xfff8f3e9),
            ),
          ),
          Positioned(
            top: size * .13,
            right: size * .31,
            child: Container(
              width: size * .045,
              height: size * .045,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: .9),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
