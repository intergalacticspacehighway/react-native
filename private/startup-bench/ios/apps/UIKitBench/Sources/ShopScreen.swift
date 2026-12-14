// The benchmark screen in plain UIKit: UIStackView + Auto Layout, UILabel for text.
// Same layout, sizes, colors and data as the React Native and NitroUI versions.
import UIKit

extension UIColor {
  convenience init(hex: String) {
    var v: UInt64 = 0
    Scanner(string: String(hex.dropFirst())).scanHexInt64(&v)
    self.init(red: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1)
  }
}

private let TOP: CGFloat = 62
private let BOTTOM: CGFloat = 34

private func label(_ text: String, _ size: CGFloat, _ weight: UIFont.Weight = .regular, _ color: String = "#000000", lines: Int = 1) -> UILabel {
  let l = UILabel()
  l.text = text
  l.font = .systemFont(ofSize: size, weight: weight)
  l.textColor = UIColor(hex: color)
  l.numberOfLines = lines
  return l
}

private func stack(_ axis: NSLayoutConstraint.Axis, _ views: [UIView], spacing: CGFloat = 0,
                   align: UIStackView.Alignment = .fill, distribution: UIStackView.Distribution = .fill,
                   insets: NSDirectionalEdgeInsets = .zero) -> UIStackView {
  let s = UIStackView(arrangedSubviews: views)
  s.axis = axis
  s.spacing = spacing
  s.alignment = align
  s.distribution = distribution
  s.insetsLayoutMarginsFromSafeArea = false
  if insets != .zero {
    s.isLayoutMarginsRelativeArrangement = true
    s.directionalLayoutMargins = insets
  }
  return s
}

private func box(_ color: String, radius: CGFloat = 0) -> UIView {
  let v = UIView()
  v.backgroundColor = UIColor(hex: color)
  v.layer.cornerRadius = radius
  return v
}

private func size(_ v: UIView, _ w: CGFloat?, _ h: CGFloat?) {
  v.translatesAutoresizingMaskIntoConstraints = false
  if let w { v.widthAnchor.constraint(equalToConstant: w).isActive = true }
  if let h { v.heightAnchor.constraint(equalToConstant: h).isActive = true }
}

private func center(_ child: UIView, in parent: UIView) {
  child.translatesAutoresizingMaskIntoConstraints = false
  parent.addSubview(child)
  NSLayoutConstraint.activate([child.centerXAnchor.constraint(equalTo: parent.centerXAnchor),
                               child.centerYAnchor.constraint(equalTo: parent.centerYAnchor)])
}

private func pill(_ text: String, _ size: CGFloat, _ color: String, bg: String, radius: CGFloat, h: CGFloat, v: CGFloat) -> UIView {
  let p = box(bg, radius: radius)
  let l = label(text, size, .semibold, color)
  l.translatesAutoresizingMaskIntoConstraints = false
  l.setContentHuggingPriority(.required, for: .horizontal)
  p.addSubview(l)
  NSLayoutConstraint.activate([
    l.leadingAnchor.constraint(equalTo: p.leadingAnchor, constant: h), l.trailingAnchor.constraint(equalTo: p.trailingAnchor, constant: -h),
    l.topAnchor.constraint(equalTo: p.topAnchor, constant: v), l.bottomAnchor.constraint(equalTo: p.bottomAnchor, constant: -v),
  ])
  p.setContentHuggingPriority(.required, for: .horizontal)
  p.setContentCompressionResistancePriority(.required, for: .horizontal)
  return p
}

private func header() -> UIView {
  let texts = stack(.vertical, [label("Deliver to", 13, .regular, "#6B6B6B"), label("Home · 221B Baker Street ▾", 17, .semibold, "#111111")], spacing: 2)
  let avatar = box("#FF5A3C", radius: 20)
  size(avatar, 40, 40)
  center(label("JD", 15, .bold, "#FFFFFF"), in: avatar)
  return stack(.horizontal, [texts, avatar], align: .center, insets: .init(top: 0, leading: 16, bottom: 12, trailing: 16))
}

private func searchBar() -> UIView {
  let row = stack(.horizontal, [label("🔍", 15), label("Search restaurants or dishes", 15, .regular, "#8A8A8E"), UIView()],
                  spacing: 8, align: .center, insets: .init(top: 0, leading: 14, bottom: 0, trailing: 14))
  row.backgroundColor = UIColor(hex: "#F2F2F4")
  row.layer.cornerRadius = 12
  size(row, nil, 44)
  return stack(.vertical, [row], insets: .init(top: 0, leading: 16, bottom: 0, trailing: 16))
}

private func categoriesRow() -> UIView {
  let items: [UIView] = categories.map { c in
    let circle = box(c.tint, radius: 28)
    size(circle, 56, 56)
    center(label(c.emoji, 26), in: circle)
    let item = stack(.vertical, [circle, label(c.label, 12, .regular, "#333333")], spacing: 6, align: .center)
    size(item, 72, nil)
    return item
  }
  let content = stack(.horizontal, items, insets: .init(top: 16, leading: 12, bottom: 16, trailing: 12))
  let scroll = UIScrollView()
  scroll.showsHorizontalScrollIndicator = false
  content.translatesAutoresizingMaskIntoConstraints = false
  scroll.addSubview(content)
  NSLayoutConstraint.activate([
    content.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
    content.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
    content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
    content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
    content.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
  ])
  size(scroll, nil, 16 + 56 + 6 + 15 + 16)
  return scroll
}

private func promo() -> UIView {
  let body = label("Use code HELLO50 at checkout. Up to $15 per order.", 13, .regular, "#C9D1E3", lines: 0)
  let button = pill("Order now", 14, "#1F2A44", bg: "#FFD166", radius: 18, h: 14, v: 8)
  let texts = stack(.vertical, [label("50% off your first 3 orders", 18, .bold, "#FFFFFF"), body, button], spacing: 4, align: .leading)
  texts.setCustomSpacing(12, after: body)
  let card = stack(.horizontal, [texts, label("🛵", 48)], spacing: 12, align: .center, insets: .init(top: 16, leading: 16, bottom: 16, trailing: 16))
  card.backgroundColor = UIColor(hex: "#1F2A44")
  card.layer.cornerRadius = 16
  return stack(.vertical, [card], insets: .init(top: 0, leading: 16, bottom: 0, trailing: 16))
}

private func sectionHeader(_ title: String) -> UIView {
  stack(.horizontal, [label(title, 20, .bold, "#111111"), UIView(), label("See all", 15, .regular, "#FF5A3C")],
        align: .center, insets: .init(top: 24, leading: 16, bottom: 8, trailing: 16))
}

private func card(_ r: Restaurant) -> UIView {
  let image = box(r.tint)
  size(image, nil, 150)
  center(label(r.emoji, 64), in: image)
  if let promo = r.promo {
    let badge = pill(promo, 12, "#E63946", bg: "#FFFFFF", radius: 12, h: 10, v: 5)
    badge.translatesAutoresizingMaskIntoConstraints = false
    image.addSubview(badge)
    NSLayoutConstraint.activate([badge.topAnchor.constraint(equalTo: image.topAnchor, constant: 12),
                                 badge.leadingAnchor.constraint(equalTo: image.leadingAnchor, constant: 12)])
  }
  let heart = box("#FFFFFF", radius: 17)
  size(heart, 34, 34)
  center(label("♡", 18, .regular, "#111111"), in: heart)
  image.addSubview(heart)
  NSLayoutConstraint.activate([heart.topAnchor.constraint(equalTo: image.topAnchor, constant: 10),
                               heart.trailingAnchor.constraint(equalTo: image.trailingAnchor, constant: -10)])

  let name = label(r.name, 17, .semibold, "#111111")
  name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
  name.setContentHuggingPriority(.defaultLow, for: .horizontal)
  let rating = pill("★ " + r.rating, 13, "#1E7B34", bg: "#EEF7EE", radius: 10, h: 8, v: 3)
  let row1 = stack(.horizontal, [name, rating], spacing: 8, align: .center)
  let meta = label("\(r.cuisine) · \(r.price) · \(r.reviews) ratings", 13, .regular, "#6B6B6B")
  var row3Views: [UIView] = [label("\(r.eta) · \(r.distance)", 13, .regular, "#6B6B6B"), UIView()]
  if r.freeDelivery { row3Views.append(pill("Free delivery", 12, "#FF5A3C", bg: "#FFF1EC", radius: 8, h: 8, v: 3)) }
  let row3 = stack(.horizontal, row3Views, align: .center)
  let body = stack(.vertical, [row1, meta, row3], spacing: 4, insets: .init(top: 12, leading: 12, bottom: 12, trailing: 12))

  let c = stack(.vertical, [image, body])
  c.backgroundColor = .white
  c.layer.cornerRadius = 16
  c.layer.borderWidth = 1
  c.layer.borderColor = UIColor(hex: "#ECECEC").cgColor
  c.clipsToBounds = true
  return stack(.vertical, [c], insets: .init(top: 12, leading: 16, bottom: 0, trailing: 16))
}

private func tabBar() -> UIView {
  let items: [UIView] = tabs.enumerated().map { i, t in
    stack(.vertical, [label(t.emoji, 20), label(t.label, 11, i == 0 ? .semibold : .regular, i == 0 ? "#FF5A3C" : "#8A8A8E")],
          spacing: 2, align: .center)
  }
  let row = stack(.horizontal, items, align: .center, distribution: .fillEqually, insets: .init(top: 0, leading: 0, bottom: BOTTOM, trailing: 0))
  row.backgroundColor = UIColor(hex: "#FAFAFA")
  let border = box("#E5E5E5")
  border.translatesAutoresizingMaskIntoConstraints = false
  row.addSubview(border)
  NSLayoutConstraint.activate([border.topAnchor.constraint(equalTo: row.topAnchor), border.leadingAnchor.constraint(equalTo: row.leadingAnchor),
                               border.trailingAnchor.constraint(equalTo: row.trailingAnchor), border.heightAnchor.constraint(equalToConstant: 1)])
  return row
}

enum ShopScreen {
  static func make() -> UIView {
    let root = UIView()
    root.backgroundColor = .white

    var sections: [UIView] = [header(), searchBar(), categoriesRow(), promo(), sectionHeader("Popular near you")]
    sections += restaurants.map(card)
    let content = stack(.vertical, sections, insets: .init(top: TOP, leading: 0, bottom: 84 + BOTTOM, trailing: 0))

    let scroll = UIScrollView()
    scroll.contentInsetAdjustmentBehavior = .never
    scroll.translatesAutoresizingMaskIntoConstraints = false
    content.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(scroll)
    scroll.addSubview(content)
    let bar = tabBar()
    bar.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(bar)
    NSLayoutConstraint.activate([
      scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      scroll.topAnchor.constraint(equalTo: root.topAnchor), scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor),
      content.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
      content.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
      content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
      content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
      content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
      bar.leadingAnchor.constraint(equalTo: root.leadingAnchor), bar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      bar.bottomAnchor.constraint(equalTo: root.bottomAnchor), bar.heightAnchor.constraint(equalToConstant: 50 + BOTTOM),
    ])
    return root
  }
}
