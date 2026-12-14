// The benchmark screen in UIKit with manual frames: no Auto Layout, no stack views.
// All frames are computed once, top to bottom, with `sizeThatFits` for the labels.
import UIKit

private let TOP: CGFloat = 62
private let BOTTOM: CGFloat = 34

private func makeLabel(_ text: String, _ size: CGFloat, _ weight: UIFont.Weight = .regular, _ color: String = "#000000", lines: Int = 1) -> UILabel {
  let l = UILabel()
  l.text = text
  l.font = .systemFont(ofSize: size, weight: weight)
  l.textColor = UIColor(hex: color)
  l.numberOfLines = lines
  return l
}

private func makeBox(_ color: String, radius: CGFloat = 0) -> UIView {
  let v = UIView()
  v.backgroundColor = UIColor(hex: color)
  v.layer.cornerRadius = radius
  return v
}

/// Adds `l` to `parent` at (x, y) with its fitting size (limited to `maxWidth`). Returns its frame.
@discardableResult
private func place(_ l: UILabel, in parent: UIView, x: CGFloat, y: CGFloat, maxWidth: CGFloat = .greatestFiniteMagnitude) -> CGRect {
  let s = l.sizeThatFits(CGSize(width: maxWidth, height: .greatestFiniteMagnitude))
  l.frame = CGRect(x: x, y: y, width: min(ceil(s.width), maxWidth), height: ceil(s.height))
  parent.addSubview(l)
  return l.frame
}

private func centerLabel(_ l: UILabel, in box: UIView) {
  let s = l.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude))
  l.frame = CGRect(x: (box.bounds.width - ceil(s.width)) / 2, y: (box.bounds.height - ceil(s.height)) / 2, width: ceil(s.width), height: ceil(s.height))
  box.addSubview(l)
}

/// A pill: label with padding inside a rounded box. Returns the box, sized; the caller sets its origin.
private func makePill(_ text: String, _ size: CGFloat, _ color: String, bg: String, radius: CGFloat, h: CGFloat, v: CGFloat) -> UIView {
  let l = makeLabel(text, size, .semibold, color)
  let s = l.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude))
  let p = makeBox(bg, radius: radius)
  p.frame = CGRect(x: 0, y: 0, width: ceil(s.width) + 2 * h, height: ceil(s.height) + 2 * v)
  l.frame = CGRect(x: h, y: v, width: ceil(s.width), height: ceil(s.height))
  p.addSubview(l)
  return p
}

enum ShopScreenFrames {
  static func make(bounds: CGRect) -> UIView {
    let W = bounds.width
    let root = UIView(frame: bounds)
    root.backgroundColor = .white
    let scroll = UIScrollView(frame: bounds)
    scroll.contentInsetAdjustmentBehavior = .never
    root.addSubview(scroll)
    var y = TOP

    // Header
    let avatar = makeBox("#FF5A3C", radius: 20)
    let caption = makeLabel("Deliver to", 13, .regular, "#6B6B6B")
    let address = makeLabel("Home · 221B Baker Street ▾", 17, .semibold, "#111111")
    let textMax = W - 32 - 40
    let c1 = caption.sizeThatFits(CGSize(width: textMax, height: .greatestFiniteMagnitude))
    let a1 = address.sizeThatFits(CGSize(width: textMax, height: .greatestFiniteMagnitude))
    let textsH = ceil(c1.height) + 2 + ceil(a1.height)
    let headerH = max(textsH, 40)
    let ty = y + (headerH - textsH) / 2
    place(caption, in: scroll, x: 16, y: ty, maxWidth: textMax)
    place(address, in: scroll, x: 16, y: ty + ceil(c1.height) + 2, maxWidth: textMax)
    avatar.frame = CGRect(x: W - 16 - 40, y: y + (headerH - 40) / 2, width: 40, height: 40)
    scroll.addSubview(avatar)
    centerLabel(makeLabel("JD", 15, .bold, "#FFFFFF"), in: avatar)
    y += headerH + 12

    // Search
    let search = makeBox("#F2F2F4", radius: 12)
    search.frame = CGRect(x: 16, y: y, width: W - 32, height: 44)
    scroll.addSubview(search)
    let icon = makeLabel("🔍", 15)
    let iconSize = icon.sizeThatFits(CGSize(width: 100, height: 100))
    icon.frame = CGRect(x: 14, y: (44 - ceil(iconSize.height)) / 2, width: ceil(iconSize.width), height: ceil(iconSize.height))
    search.addSubview(icon)
    let hint = makeLabel("Search restaurants or dishes", 15, .regular, "#8A8A8E")
    let hintSize = hint.sizeThatFits(CGSize(width: W, height: 100))
    hint.frame = CGRect(x: icon.frame.maxX + 8, y: (44 - ceil(hintSize.height)) / 2, width: ceil(hintSize.width), height: ceil(hintSize.height))
    search.addSubview(hint)
    y += 44

    // Categories
    let labelH = ceil(makeLabel("Burgers", 12).sizeThatFits(CGSize(width: 100, height: 100)).height)
    let catH = 16 + 56 + 6 + labelH + 16
    let cats = UIScrollView(frame: CGRect(x: 0, y: y, width: W, height: catH))
    cats.showsHorizontalScrollIndicator = false
    cats.contentSize = CGSize(width: 24 + 72 * CGFloat(categories.count), height: catH)
    for (i, c) in categories.enumerated() {
      let x = 12 + 72 * CGFloat(i)
      let circle = makeBox(c.tint, radius: 28)
      circle.frame = CGRect(x: x + 8, y: 16, width: 56, height: 56)
      cats.addSubview(circle)
      centerLabel(makeLabel(c.emoji, 26), in: circle)
      let l = makeLabel(c.label, 12, .regular, "#333333")
      let s = l.sizeThatFits(CGSize(width: 200, height: 100))
      l.frame = CGRect(x: x + (72 - ceil(s.width)) / 2, y: 16 + 56 + 6, width: ceil(s.width), height: ceil(s.height))
      cats.addSubview(l)
    }
    scroll.addSubview(cats)
    y += catH

    // Promo
    let promoCard = makeBox("#1F2A44", radius: 16)
    let cardW = W - 32
    let scooter = makeLabel("🛵", 48)
    let scooterSize = scooter.sizeThatFits(CGSize(width: 200, height: 200))
    let textW = cardW - 32 - 12 - ceil(scooterSize.width)
    let title = place(makeLabel("50% off your first 3 orders", 18, .bold, "#FFFFFF"), in: promoCard, x: 16, y: 16, maxWidth: textW)
    let body = place(makeLabel("Use code HELLO50 at checkout. Up to $15 per order.", 13, .regular, "#C9D1E3", lines: 0),
                     in: promoCard, x: 16, y: title.maxY + 4, maxWidth: textW)
    let button = makePill("Order now", 14, "#1F2A44", bg: "#FFD166", radius: 18, h: 14, v: 8)
    button.frame.origin = CGPoint(x: 16, y: body.maxY + 12)
    promoCard.addSubview(button)
    let promoH = button.frame.maxY + 16
    promoCard.frame = CGRect(x: 16, y: y, width: cardW, height: promoH)
    scooter.frame = CGRect(x: cardW - 16 - ceil(scooterSize.width), y: (promoH - ceil(scooterSize.height)) / 2,
                           width: ceil(scooterSize.width), height: ceil(scooterSize.height))
    promoCard.addSubview(scooter)
    scroll.addSubview(promoCard)
    y += promoH

    // Section header
    y += 24
    let sTitle = makeLabel("Popular near you", 20, .bold, "#111111")
    let sSize = sTitle.sizeThatFits(CGSize(width: W, height: 100))
    let seeAll = makeLabel("See all", 15, .regular, "#FF5A3C")
    let seeSize = seeAll.sizeThatFits(CGSize(width: W, height: 100))
    let rowH = max(ceil(sSize.height), ceil(seeSize.height))
    sTitle.frame = CGRect(x: 16, y: y + (rowH - ceil(sSize.height)) / 2, width: ceil(sSize.width), height: ceil(sSize.height))
    seeAll.frame = CGRect(x: W - 16 - ceil(seeSize.width), y: y + (rowH - ceil(seeSize.height)) / 2, width: ceil(seeSize.width), height: ceil(seeSize.height))
    scroll.addSubview(sTitle)
    scroll.addSubview(seeAll)
    y += rowH + 8

    // Cards
    for r in restaurants {
      y += 12
      let card = UIView()
      card.backgroundColor = .white
      card.layer.cornerRadius = 16
      card.layer.borderWidth = 1
      card.layer.borderColor = UIColor(hex: "#ECECEC").cgColor
      card.clipsToBounds = true
      let image = makeBox(r.tint)
      image.frame = CGRect(x: 0, y: 0, width: cardW, height: 150)
      card.addSubview(image)
      centerLabel(makeLabel(r.emoji, 64), in: image)
      if let promo = r.promo {
        let badge = makePill(promo, 12, "#E63946", bg: "#FFFFFF", radius: 12, h: 10, v: 5)
        badge.frame.origin = CGPoint(x: 12, y: 12)
        image.addSubview(badge)
      }
      let heart = makeBox("#FFFFFF", radius: 17)
      heart.frame = CGRect(x: cardW - 10 - 34, y: 10, width: 34, height: 34)
      image.addSubview(heart)
      centerLabel(makeLabel("♡", 18, .regular, "#111111"), in: heart)

      var by: CGFloat = 150 + 12
      let rating = makePill("★ " + r.rating, 13, "#1E7B34", bg: "#EEF7EE", radius: 10, h: 8, v: 3)
      let name = makeLabel(r.name, 17, .semibold, "#111111")
      let nameMax = cardW - 24 - 8 - rating.frame.width
      let nameSize = name.sizeThatFits(CGSize(width: nameMax, height: 100))
      let row1H = max(ceil(nameSize.height), rating.frame.height)
      name.frame = CGRect(x: 12, y: by + (row1H - ceil(nameSize.height)) / 2, width: min(ceil(nameSize.width), nameMax), height: ceil(nameSize.height))
      rating.frame.origin = CGPoint(x: cardW - 12 - rating.frame.width, y: by + (row1H - rating.frame.height) / 2)
      card.addSubview(name)
      card.addSubview(rating)
      by += row1H + 4
      let meta = place(makeLabel("\(r.cuisine) · \(r.price) · \(r.reviews) ratings", 13, .regular, "#6B6B6B"), in: card, x: 12, y: by, maxWidth: cardW - 24)
      by = meta.maxY + 4
      let eta = makeLabel("\(r.eta) · \(r.distance)", 13, .regular, "#6B6B6B")
      let etaSize = eta.sizeThatFits(CGSize(width: cardW, height: 100))
      var row3H = ceil(etaSize.height)
      if r.freeDelivery {
        let free = makePill("Free delivery", 12, "#FF5A3C", bg: "#FFF1EC", radius: 8, h: 8, v: 3)
        row3H = max(row3H, free.frame.height)
        free.frame.origin = CGPoint(x: cardW - 12 - free.frame.width, y: by + (row3H - free.frame.height) / 2)
        card.addSubview(free)
      }
      eta.frame = CGRect(x: 12, y: by + (row3H - ceil(etaSize.height)) / 2, width: ceil(etaSize.width), height: ceil(etaSize.height))
      card.addSubview(eta)
      by += row3H + 12
      card.frame = CGRect(x: 16, y: y, width: cardW, height: by)
      scroll.addSubview(card)
      y += by
    }
    scroll.contentSize = CGSize(width: W, height: y + 84 + BOTTOM)

    // Tab bar
    let bar = makeBox("#FAFAFA")
    bar.frame = CGRect(x: 0, y: bounds.height - 50 - BOTTOM, width: W, height: 50 + BOTTOM)
    let border = makeBox("#E5E5E5")
    border.frame = CGRect(x: 0, y: 0, width: W, height: 1)
    bar.addSubview(border)
    let tabW = W / CGFloat(tabs.count)
    for (i, t) in tabs.enumerated() {
      let e = makeLabel(t.emoji, 20)
      let l = makeLabel(t.label, 11, i == 0 ? .semibold : .regular, i == 0 ? "#FF5A3C" : "#8A8A8E")
      let es = e.sizeThatFits(CGSize(width: 100, height: 100)), ls = l.sizeThatFits(CGSize(width: 100, height: 100))
      let h = ceil(es.height) + 2 + ceil(ls.height)
      let top = (50 - h) / 2
      e.frame = CGRect(x: tabW * CGFloat(i) + (tabW - ceil(es.width)) / 2, y: top, width: ceil(es.width), height: ceil(es.height))
      l.frame = CGRect(x: tabW * CGFloat(i) + (tabW - ceil(ls.width)) / 2, y: top + ceil(es.height) + 2, width: ceil(ls.width), height: ceil(ls.height))
      bar.addSubview(e)
      bar.addSubview(l)
    }
    root.addSubview(bar)
    return root
  }
}
