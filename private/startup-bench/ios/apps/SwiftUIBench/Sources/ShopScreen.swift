import SwiftUI

extension Color {
  init(hex: String) {
    var v: UInt64 = 0
    Scanner(string: String(hex.dropFirst())).scanHexInt64(&v)
    self.init(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
  }
}

private let TOP: CGFloat = 62
private let BOTTOM: CGFloat = 34
private let lazy = ProcessInfo.processInfo.environment["BENCH_SWIFTUI_LAZY"] == "1"

private extension Text {
  func style(_ size: CGFloat, _ weight: Font.Weight = .regular, _ color: String = "#000000") -> Text {
    font(.system(size: size, weight: weight)).foregroundColor(Color(hex: color))
  }
}

struct ShopScreen: View {
  var body: some View {
    ZStack(alignment: .bottom) {
      ScrollView {
        if lazy {
          LazyVStack(alignment: .leading, spacing: 0) { content }
        } else {
          VStack(alignment: .leading, spacing: 0) { content }
        }
      }
      TabBar()
    }
    .background(Color.white)
    .ignoresSafeArea()
  }

  @ViewBuilder var content: some View {
    Color.clear.frame(height: TOP)
    Header()
    SearchBar()
    Categories()
    Promo()
    SectionHeader(title: "Popular near you")
    ForEach(restaurants.indices, id: \.self) { i in
      RestaurantCard(r: restaurants[i])
    }
    Color.clear.frame(height: 84 + BOTTOM)
  }
}

struct Header: View {
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 2) {
        Text("Deliver to").style(13, .regular, "#6B6B6B")
        Text("Home · 221B Baker Street ▾").style(17, .semibold, "#111111")
      }
      Spacer(minLength: 0)
      Text("JD").style(15, .bold, "#FFFFFF")
        .frame(width: 40, height: 40)
        .background(Circle().fill(Color(hex: "#FF5A3C")))
    }
    .padding(.horizontal, 16)
    .padding(.bottom, 12)
  }
}

struct SearchBar: View {
  var body: some View {
    HStack(spacing: 8) {
      Text("🔍").style(15)
      Text("Search restaurants or dishes").style(15, .regular, "#8A8A8E")
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 14)
    .frame(height: 44)
    .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: "#F2F2F4")))
    .padding(.horizontal, 16)
  }
}

struct Categories: View {
  var body: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 0) {
        ForEach(categories.indices, id: \.self) { i in
          let c = categories[i]
          VStack(spacing: 6) {
            Text(c.emoji).style(26)
              .frame(width: 56, height: 56)
              .background(Circle().fill(Color(hex: c.tint)))
            Text(c.label).style(12, .regular, "#333333")
          }
          .frame(width: 72)
        }
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 16)
    }
  }
}

struct Promo: View {
  var body: some View {
    HStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 0) {
        Text("50% off your first 3 orders").style(18, .bold, "#FFFFFF")
        Text("Use code HELLO50 at checkout. Up to $15 per order.").style(13, .regular, "#C9D1E3")
          .padding(.top, 4)
        Text("Order now").style(14, .semibold, "#1F2A44")
          .padding(.horizontal, 14)
          .padding(.vertical, 8)
          .background(Capsule().fill(Color(hex: "#FFD166")))
          .padding(.top, 12)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Text("🛵").style(48)
    }
    .padding(16)
    .background(RoundedRectangle(cornerRadius: 16).fill(Color(hex: "#1F2A44")))
    .padding(.horizontal, 16)
  }
}

struct SectionHeader: View {
  let title: String
  var body: some View {
    HStack {
      Text(title).style(20, .bold, "#111111")
      Spacer()
      Text("See all").style(15, .regular, "#FF5A3C")
    }
    .padding(.horizontal, 16)
    .padding(.top, 24)
    .padding(.bottom, 8)
  }
}

struct RestaurantCard: View {
  let r: Restaurant
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ZStack {
        Color(hex: r.tint)
        Text(r.emoji).style(64)
        if let promo = r.promo {
          Text(promo).style(12, .bold, "#E63946")
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(12)
        }
        Text("♡").style(18, .regular, "#111111")
          .frame(width: 34, height: 34)
          .background(Circle().fill(Color.white))
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
          .padding(10)
      }
      .frame(height: 150)
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 8) {
          Text(r.name).style(17, .semibold, "#111111").lineLimit(1)
          Spacer(minLength: 0)
          Text("★ \(r.rating)").style(13, .semibold, "#1E7B34")
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: "#EEF7EE")))
        }
        Text("\(r.cuisine) · \(r.price) · \(r.reviews) ratings").style(13, .regular, "#6B6B6B")
          .padding(.top, 4)
        HStack {
          Text("\(r.eta) · \(r.distance)").style(13, .regular, "#6B6B6B")
            .padding(.top, 4)
          Spacer(minLength: 0)
          if r.freeDelivery {
            Text("Free delivery").style(12, .semibold, "#FF5A3C")
              .padding(.horizontal, 8)
              .padding(.vertical, 3)
              .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: "#FFF1EC")))
              .padding(.top, 4)
          }
        }
      }
      .padding(12)
    }
    .background(Color.white)
    .clipShape(RoundedRectangle(cornerRadius: 16))
    .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color(hex: "#ECECEC"), lineWidth: 1))
    .padding(.horizontal, 16)
    .padding(.top, 12)
  }
}

struct TabBar: View {
  var body: some View {
    VStack(spacing: 0) {
      Color(hex: "#E5E5E5").frame(height: 1)
      HStack(spacing: 0) {
        ForEach(tabs.indices, id: \.self) { i in
          VStack(spacing: 2) {
            Text(tabs[i].emoji).style(20)
            Text(tabs[i].label).style(11, i == 0 ? .semibold : .regular, i == 0 ? "#FF5A3C" : "#8A8A8E")
          }
          .frame(maxWidth: .infinity)
        }
      }
      .frame(height: 49)
      Color.clear.frame(height: BOTTOM)
    }
    .background(Color(hex: "#FAFAFA"))
  }
}
