// Same data as the React Native and NitroUI apps (data.ts).
struct Category { let emoji, label, tint: String }
struct Restaurant {
  let name, emoji, cuisine, price, rating, reviews, eta, distance, tint: String
  let freeDelivery: Bool
  let promo: String?
}

let categories: [Category] = [
  .init(emoji: "🍔", label: "Burgers", tint: "#FFE8D6"), .init(emoji: "🍕", label: "Pizza", tint: "#FFE3E3"),
  .init(emoji: "🍣", label: "Sushi", tint: "#E3F2FF"), .init(emoji: "🌮", label: "Mexican", tint: "#FFF4D6"),
  .init(emoji: "🥗", label: "Healthy", tint: "#E4F8E4"), .init(emoji: "🍜", label: "Noodles", tint: "#F3E8FF"),
  .init(emoji: "🥐", label: "Bakery", tint: "#FDF0E0"), .init(emoji: "🍦", label: "Dessert", tint: "#FFE6F2"),
  .init(emoji: "☕️", label: "Coffee", tint: "#EFE7E1"), .init(emoji: "🍛", label: "Indian", tint: "#FFF0D9"),
]

private let names = [
  "Smash Bros Burgers", "Nonna Rosa Pizzeria", "Kaito Sushi Bar", "La Taqueria Azul",
  "Green Bowl Co.", "Ramen Ichiban", "Maison Croissant", "Gelato Lab",
  "Third Wave Coffee", "Spice Route Kitchen", "Bao House", "The Poke Spot",
  "Seoul Fried Chicken", "Falafel & Friends", "Pho Saigon",
]
private let emojis = ["🍔", "🍕", "🍣", "🌮", "🥗", "🍜", "🥐", "🍨", "☕️", "🍛", "🥟", "🐟", "🍗", "🧆", "🍲"]
private let cuisines = [
  "Burgers · American", "Pizza · Italian", "Sushi · Japanese", "Tacos · Mexican", "Salads · Healthy",
  "Ramen · Japanese", "Bakery · French", "Ice cream · Dessert", "Coffee · Breakfast", "Curry · Indian",
  "Dumplings · Chinese", "Poke · Hawaiian", "Chicken · Korean", "Falafel · Middle Eastern", "Pho · Vietnamese",
]
private let tints = [
  "#F4A261", "#E76F51", "#2A9D8F", "#E9C46A", "#8AB17D", "#B56576", "#D4A373", "#F28482",
  "#6D597A", "#E07A5F", "#81B29A", "#3D85C6", "#C1121F", "#BC6C25", "#588157",
]
private let promos: [String?] = ["20% off", nil, "Buy 1 get 1", nil, nil, "$5 off $25", nil, "Free dessert", nil, nil, "15% off", nil, nil, nil, "2 for $15"]

private func fixed1(_ x: Double) -> String { String(format: "%.1f", x) }

let restaurants: [Restaurant] = names.indices.map { i in
  Restaurant(
    name: names[i], emoji: emojis[i], cuisine: cuisines[i],
    price: String(repeating: "$", count: i % 3 + 1),
    rating: fixed1(4 + Double((i * 7) % 10) / 10),
    reviews: "\((i * 37) % 9 + 1).\((i * 3) % 10)k",
    eta: "\(15 + (i % 5) * 5)–\(25 + (i % 5) * 5) min",
    distance: fixed1(0.4 + Double((i * 13) % 30) / 10) + " km",
    tint: tints[i], freeDelivery: i % 3 == 0, promo: promos[i])
}

let tabs: [(emoji: String, label: String)] = [("🏠", "Home"), ("🔎", "Search"), ("🧾", "Orders"), ("👤", "Account")]
