import { Prisma } from '../generated/prisma/client.js';

export const DEFAULT_MENU: Omit<Prisma.MenuItemCreateManyInput, 'outletId'>[] =
  [
    {
      code: 'aren-latte',
      name: 'Kopi Susu Gula Aren',
      category: 'Kopi susu',
      description: 'Espresso, susu segar, gula aren',
      price: 28000,
      accent: 12027994,
      modifierGroups: [
        {
          id: 'temperature',
          title: 'Sajikan',
          required: true,
          maxSelections: 1,
          options: [
            { id: 'iced', name: 'Dingin', priceAdjustment: 0 },
            { id: 'hot', name: 'Panas', priceAdjustment: 0 },
          ],
        },
        {
          id: 'milk',
          title: 'Susu',
          required: true,
          maxSelections: 1,
          options: [
            { id: 'fresh-milk', name: 'Susu segar', priceAdjustment: 0 },
            { id: 'oat-milk', name: 'Oat milk', priceAdjustment: 8000 },
          ],
        },
        {
          id: 'sweetness',
          title: 'Tingkat gula',
          required: false,
          maxSelections: 1,
          options: [
            { id: 'normal', name: 'Normal', priceAdjustment: 0 },
            { id: 'less-sugar', name: 'Less sugar', priceAdjustment: 0 },
            { id: 'no-sugar', name: 'Tanpa gula', priceAdjustment: 0 },
          ],
        },
        {
          id: 'extras',
          title: 'Tambahan',
          required: false,
          maxSelections: 2,
          options: [
            { id: 'extra-shot', name: 'Extra shot', priceAdjustment: 9000 },
            { id: 'vanilla', name: 'Vanilla', priceAdjustment: 5000 },
          ],
        },
      ],
    },
    {
      code: 'cappuccino',
      name: 'Cappuccino',
      category: 'Kopi susu',
      description: 'Double espresso & silky milk',
      price: 32000,
      accent: 12951933,
      modifierGroups: [
        {
          id: 'temperature',
          title: 'Sajikan',
          required: true,
          maxSelections: 1,
          options: [
            { id: 'hot', name: 'Panas', priceAdjustment: 0 },
            { id: 'iced', name: 'Dingin', priceAdjustment: 0 },
          ],
        },
        {
          id: 'extras',
          title: 'Tambahan',
          required: false,
          maxSelections: 2,
          options: [
            { id: 'extra-shot', name: 'Extra shot', priceAdjustment: 9000 },
            { id: 'oat-milk', name: 'Oat milk', priceAdjustment: 8000 },
          ],
        },
      ],
    },
    {
      code: 'butterscotch-sea-salt',
      name: 'Butterscotch Sea Salt',
      category: 'Kopi susu',
      description: 'Espresso, butterscotch, sea salt',
      price: 34000,
      accent: 13675894,
      modifierGroups: [
        {
          id: 'temperature',
          title: 'Sajikan',
          required: true,
          maxSelections: 1,
          options: [
            { id: 'iced', name: 'Dingin', priceAdjustment: 0 },
            { id: 'hot', name: 'Panas', priceAdjustment: 0 },
          ],
        },
        {
          id: 'extras',
          title: 'Tambahan',
          required: false,
          maxSelections: 2,
          options: [
            { id: 'extra-shot', name: 'Extra shot', priceAdjustment: 9000 },
            { id: 'oat-milk', name: 'Oat milk', priceAdjustment: 8000 },
          ],
        },
      ],
    },
    {
      code: 'americano',
      name: 'Americano',
      category: 'Espresso',
      description: 'Double espresso, clean finish',
      price: 24000,
      accent: 8947022,
      modifierGroups: [
        {
          id: 'temperature',
          title: 'Sajikan',
          required: true,
          maxSelections: 1,
          options: [
            { id: 'hot', name: 'Panas', priceAdjustment: 0 },
            { id: 'iced', name: 'Dingin', priceAdjustment: 0 },
          ],
        },
        {
          id: 'extras',
          title: 'Tambahan',
          required: false,
          maxSelections: 1,
          options: [
            { id: 'extra-shot', name: 'Extra shot', priceAdjustment: 9000 },
          ],
        },
      ],
    },
    {
      code: 'matcha-cloud',
      name: 'Matcha Cloud',
      category: 'Non-kopi',
      description: 'Uji matcha, susu, vanilla cream',
      price: 35000,
      accent: 9547387,
      modifierGroups: [
        {
          id: 'temperature',
          title: 'Sajikan',
          required: true,
          maxSelections: 1,
          options: [
            { id: 'iced', name: 'Dingin', priceAdjustment: 0 },
            { id: 'hot', name: 'Panas', priceAdjustment: 0 },
          ],
        },
        {
          id: 'milk',
          title: 'Susu',
          required: true,
          maxSelections: 1,
          options: [
            { id: 'fresh-milk', name: 'Susu segar', priceAdjustment: 0 },
            { id: 'oat-milk', name: 'Oat milk', priceAdjustment: 8000 },
          ],
        },
      ],
    },
    {
      code: 'chocolate-sea-salt',
      name: 'Chocolate Sea Salt',
      category: 'Non-kopi',
      description: 'Dark chocolate, sea salt cream',
      price: 33000,
      accent: 7757389,
      modifierGroups: [
        {
          id: 'temperature',
          title: 'Sajikan',
          required: true,
          maxSelections: 1,
          options: [
            { id: 'iced', name: 'Dingin', priceAdjustment: 0 },
            { id: 'hot', name: 'Panas', priceAdjustment: 0 },
          ],
        },
        {
          id: 'milk',
          title: 'Susu',
          required: true,
          maxSelections: 1,
          options: [
            { id: 'fresh-milk', name: 'Susu segar', priceAdjustment: 0 },
            { id: 'oat-milk', name: 'Oat milk', priceAdjustment: 8000 },
          ],
        },
      ],
    },
    {
      code: 'espresso-tonic',
      name: 'Espresso Tonic',
      category: 'Segar',
      description: 'Citrus tonic, double shot',
      price: 31000,
      accent: 13738607,
      modifierGroups: [
        {
          id: 'extras',
          title: 'Tambahan',
          required: false,
          maxSelections: 1,
          options: [
            { id: 'extra-shot', name: 'Extra shot', priceAdjustment: 9000 },
            { id: 'lemon', name: 'Lemon', priceAdjustment: 4000 },
          ],
        },
      ],
    },
    {
      code: 'filter-of-the-day',
      name: 'Filter of the Day',
      category: 'Espresso',
      description: 'Single origin, diseduh perlahan',
      price: 36000,
      accent: 10744914,
      modifierGroups: [
        {
          id: 'temperature',
          title: 'Sajikan',
          required: true,
          maxSelections: 1,
          options: [
            { id: 'hot', name: 'Panas', priceAdjustment: 0 },
            { id: 'iced', name: 'Dingin', priceAdjustment: 0 },
          ],
        },
      ],
    },
    {
      code: 'strawberry-matcha',
      name: 'Strawberry Matcha',
      category: 'Non-kopi',
      description: 'Matcha, strawberry, fresh milk',
      price: 38000,
      accent: 12419453,
      status: 'INACTIVE',
      modifierGroups: [],
    },
  ];
