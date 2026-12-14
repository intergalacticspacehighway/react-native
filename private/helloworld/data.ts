// Shared data for the launch benchmark. Both apps (React Native and NitroUI) import a copy of this file.

export type Category = { id: string; emoji: string; label: string; tint: string };
export type Restaurant = {
  id: string;
  name: string;
  emoji: string;
  cuisine: string;
  price: string;
  rating: string;
  reviews: string;
  eta: string;
  distance: string;
  tint: string;
  freeDelivery: boolean;
  promo: string | null;
};
export type Tab = { id: string; emoji: string; label: string };

export const CATEGORIES: Category[] = [
  { id: 'c1', emoji: '🍔', label: 'Burgers', tint: '#FFE8D6' },
  { id: 'c2', emoji: '🍕', label: 'Pizza', tint: '#FFE3E3' },
  { id: 'c3', emoji: '🍣', label: 'Sushi', tint: '#E3F2FF' },
  { id: 'c4', emoji: '🌮', label: 'Mexican', tint: '#FFF4D6' },
  { id: 'c5', emoji: '🥗', label: 'Healthy', tint: '#E4F8E4' },
  { id: 'c6', emoji: '🍜', label: 'Noodles', tint: '#F3E8FF' },
  { id: 'c7', emoji: '🥐', label: 'Bakery', tint: '#FDF0E0' },
  { id: 'c8', emoji: '🍦', label: 'Dessert', tint: '#FFE6F2' },
  { id: 'c9', emoji: '☕️', label: 'Coffee', tint: '#EFE7E1' },
  { id: 'c10', emoji: '🍛', label: 'Indian', tint: '#FFF0D9' },
];

const NAMES = [
  'Smash Bros Burgers', 'Nonna Rosa Pizzeria', 'Kaito Sushi Bar', 'La Taqueria Azul',
  'Green Bowl Co.', 'Ramen Ichiban', 'Maison Croissant', 'Gelato Lab',
  'Third Wave Coffee', 'Spice Route Kitchen', 'Bao House', 'The Poke Spot',
  'Seoul Fried Chicken', 'Falafel & Friends', 'Pho Saigon',
];
const EMOJI = ['🍔', '🍕', '🍣', '🌮', '🥗', '🍜', '🥐', '🍨', '☕️', '🍛', '🥟', '🐟', '🍗', '🧆', '🍲'];
const CUISINE = [
  'Burgers · American', 'Pizza · Italian', 'Sushi · Japanese', 'Tacos · Mexican', 'Salads · Healthy',
  'Ramen · Japanese', 'Bakery · French', 'Ice cream · Dessert', 'Coffee · Breakfast', 'Curry · Indian',
  'Dumplings · Chinese', 'Poke · Hawaiian', 'Chicken · Korean', 'Falafel · Middle Eastern', 'Pho · Vietnamese',
];
const TINTS = [
  '#F4A261', '#E76F51', '#2A9D8F', '#E9C46A', '#8AB17D', '#B56576', '#D4A373', '#F28482',
  '#6D597A', '#E07A5F', '#81B29A', '#3D85C6', '#C1121F', '#BC6C25', '#588157',
];
const PROMOS = ['20% off', null, 'Buy 1 get 1', null, null, '$5 off $25', null, 'Free dessert', null, null, '15% off', null, null, null, '2 for $15'];

export const RESTAURANTS: Restaurant[] = NAMES.map((name, i) => ({
  id: 'r' + i,
  name,
  emoji: EMOJI[i],
  cuisine: CUISINE[i],
  price: '$'.repeat((i % 3) + 1),
  rating: (4 + ((i * 7) % 10) / 10).toFixed(1),
  reviews: ((i * 37) % 9) + 1 + '.' + ((i * 3) % 10) + 'k',
  eta: 15 + (i % 5) * 5 + '–' + (25 + (i % 5) * 5) + ' min',
  distance: (0.4 + ((i * 13) % 30) / 10).toFixed(1) + ' km',
  tint: TINTS[i],
  freeDelivery: i % 3 === 0,
  promo: PROMOS[i],
}));

export const TABS: Tab[] = [
  { id: 't1', emoji: '🏠', label: 'Home' },
  { id: 't2', emoji: '🔎', label: 'Search' },
  { id: 't3', emoji: '🧾', label: 'Orders' },
  { id: 't4', emoji: '👤', label: 'Account' },
];
