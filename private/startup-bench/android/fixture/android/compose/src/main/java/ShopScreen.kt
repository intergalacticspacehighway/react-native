package org.reactjs.startup.compose

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

// Same screen as ../../shop/App.tsx: fixed sizes and colors.
private data class Category(val emoji: String, val label: String, val tint: Long)

private data class Restaurant(
    val name: String,
    val emoji: String,
    val cuisine: String,
    val price: String,
    val rating: String,
    val reviews: String,
    val eta: String,
    val distance: String,
    val tint: Long,
    val freeDelivery: Boolean,
    val promo: String?,
)

private val CATEGORIES =
    listOf(
        Category("🍔", "Burgers", 0xFFFFE8D6),
        Category("🍕", "Pizza", 0xFFFFE3E3),
        Category("🍣", "Sushi", 0xFFE3F2FF),
        Category("🌮", "Mexican", 0xFFFFF4D6),
        Category("🥗", "Healthy", 0xFFE4F8E4),
        Category("🍜", "Noodles", 0xFFF3E8FF),
        Category("🥐", "Bakery", 0xFFFDF0E0),
        Category("🍦", "Dessert", 0xFFFFE6F2),
        Category("☕️", "Coffee", 0xFFEFE7E1),
        Category("🍛", "Indian", 0xFFFFF0D9),
    )

private val NAMES =
    listOf(
        "Smash Bros Burgers", "Nonna Rosa Pizzeria", "Kaito Sushi Bar", "La Taqueria Azul",
        "Green Bowl Co.", "Ramen Ichiban", "Maison Croissant", "Gelato Lab",
        "Third Wave Coffee", "Spice Route Kitchen", "Bao House", "The Poke Spot",
        "Seoul Fried Chicken", "Falafel & Friends", "Pho Saigon",
    )
private val EMOJI =
    listOf("🍔", "🍕", "🍣", "🌮", "🥗", "🍜", "🥐", "🍨", "☕️", "🍛", "🥟", "🐟", "🍗", "🧆", "🍲")
private val CUISINE =
    listOf(
        "Burgers · American", "Pizza · Italian", "Sushi · Japanese", "Tacos · Mexican",
        "Salads · Healthy", "Ramen · Japanese", "Bakery · French", "Ice cream · Dessert",
        "Coffee · Breakfast", "Curry · Indian", "Dumplings · Chinese", "Poke · Hawaiian",
        "Chicken · Korean", "Falafel · Middle Eastern", "Pho · Vietnamese",
    )
private val TINTS =
    listOf(
        0xFFF4A261, 0xFFE76F51, 0xFF2A9D8F, 0xFFE9C46A, 0xFF8AB17D, 0xFFB56576, 0xFFD4A373,
        0xFFF28482, 0xFF6D597A, 0xFFE07A5F, 0xFF81B29A, 0xFF3D85C6, 0xFFC1121F, 0xFFBC6C25,
        0xFF588157,
    )
private val PROMOS =
    listOf(
        "20% off", null, "Buy 1 get 1", null, null, "$5 off $25", null, "Free dessert", null, null,
        "15% off", null, null, null, "2 for $15",
    )

private fun fixed1(v: Double) = String.format(java.util.Locale.US, "%.1f", v)

private val RESTAURANTS =
    NAMES.mapIndexed { i, name ->
      Restaurant(
          name = name,
          emoji = EMOJI[i],
          cuisine = CUISINE[i],
          price = "$".repeat(i % 3 + 1),
          rating = fixed1(4 + ((i * 7) % 10) / 10.0),
          reviews = "${(i * 37) % 9 + 1}.${(i * 3) % 10}k",
          eta = "${15 + (i % 5) * 5}–${25 + (i % 5) * 5} min",
          distance = fixed1(0.4 + ((i * 13) % 30) / 10.0) + " km",
          tint = TINTS[i],
          freeDelivery = i % 3 == 0,
          promo = PROMOS[i],
      )
    }

private val TABS = listOf("🏠" to "Home", "🔎" to "Search", "🧾" to "Orders", "👤" to "Account")

private fun style(size: Int, color: Long, weight: FontWeight? = null) =
    TextStyle(fontSize = size.sp, color = Color(color), fontWeight = weight)

private val W600 = FontWeight.SemiBold
private val W700 = FontWeight.Bold

@Composable
private fun T(text: String, style: TextStyle, modifier: Modifier = Modifier, maxLines: Int = Int.MAX_VALUE) =
    BasicText(text, modifier, style, maxLines = maxLines, overflow = TextOverflow.Ellipsis)

@Composable
private fun Header() {
  Row(
      Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, bottom = 12.dp),
      verticalAlignment = Alignment.CenterVertically,
  ) {
    Column(Modifier.weight(1f)) {
      T("Deliver to", style(13, 0xFF6B6B6B))
      T("Home · 221B Baker Street ▾", style(17, 0xFF111111, W600), Modifier.padding(top = 2.dp))
    }
    Box(
        Modifier.size(40.dp).clip(RoundedCornerShape(20.dp)).background(Color(0xFFFF5A3C)),
        contentAlignment = Alignment.Center,
    ) {
      T("JD", style(15, 0xFFFFFFFF, W700))
    }
  }
}

@Composable
private fun SearchBar() {
  Row(
      Modifier.padding(horizontal = 16.dp)
          .fillMaxWidth()
          .height(44.dp)
          .clip(RoundedCornerShape(12.dp))
          .background(Color(0xFFF2F2F4))
          .padding(horizontal = 14.dp),
      verticalAlignment = Alignment.CenterVertically,
  ) {
    T("🔍", style(15, 0xFF000000), Modifier.padding(end = 8.dp))
    T("Search restaurants or dishes", style(15, 0xFF8A8A8E))
  }
}

@Composable
private fun Categories() {
  Row(
      Modifier.fillMaxWidth()
          .horizontalScroll(rememberScrollState())
          .padding(horizontal = 12.dp, vertical = 16.dp)
  ) {
    for (c in CATEGORIES) {
      Column(Modifier.width(72.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Box(
            Modifier.size(56.dp).clip(RoundedCornerShape(28.dp)).background(Color(c.tint)),
            contentAlignment = Alignment.Center,
        ) {
          T(c.emoji, style(26, 0xFF000000))
        }
        T(c.label, style(12, 0xFF333333), Modifier.padding(top = 6.dp))
      }
    }
  }
}

@Composable
private fun Promo() {
  Row(
      Modifier.padding(horizontal = 16.dp)
          .fillMaxWidth()
          .clip(RoundedCornerShape(16.dp))
          .background(Color(0xFF1F2A44))
          .padding(16.dp),
      verticalAlignment = Alignment.CenterVertically,
  ) {
    Column(Modifier.weight(1f)) {
      T("50% off your first 3 orders", style(18, 0xFFFFFFFF, W700))
      T(
          "Use code HELLO50 at checkout. Up to $15 per order.",
          style(13, 0xFFC9D1E3),
          Modifier.padding(top = 4.dp),
      )
      Box(
          Modifier.padding(top = 12.dp)
              .clip(RoundedCornerShape(18.dp))
              .background(Color(0xFFFFD166))
              .padding(horizontal = 14.dp, vertical = 8.dp)
      ) {
        T("Order now", style(14, 0xFF1F2A44, W600))
      }
    }
    T("🛵", style(48, 0xFF000000), Modifier.padding(start = 12.dp))
  }
}

@Composable
private fun SectionHeader(title: String) {
  Row(
      Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 24.dp, bottom = 8.dp),
      horizontalArrangement = Arrangement.SpaceBetween,
      verticalAlignment = Alignment.CenterVertically,
  ) {
    T(title, style(20, 0xFF111111, W700))
    T("See all", style(15, 0xFFFF5A3C))
  }
}

@Composable
private fun Pill(text: String, bg: Long, radius: Int, ts: TextStyle, modifier: Modifier = Modifier) {
  Box(
      modifier
          .clip(RoundedCornerShape(radius.dp))
          .background(Color(bg))
          .padding(horizontal = 8.dp, vertical = 3.dp)
  ) {
    T(text, ts)
  }
}

@Composable
private fun RestaurantCard(r: Restaurant) {
  val shape = RoundedCornerShape(16.dp)
  Column(
      Modifier.padding(start = 16.dp, end = 16.dp, top = 12.dp)
          .fillMaxWidth()
          .clip(shape)
          .background(Color.White)
          .border(1.dp, Color(0xFFECECEC), shape)
  ) {
    Box(
        Modifier.fillMaxWidth().height(150.dp).background(Color(r.tint)),
        contentAlignment = Alignment.Center,
    ) {
      T(r.emoji, style(64, 0xFF000000))
      if (r.promo != null) {
        Box(
            Modifier.align(Alignment.TopStart)
                .padding(top = 12.dp, start = 12.dp)
                .clip(RoundedCornerShape(12.dp))
                .background(Color.White)
                .padding(horizontal = 10.dp, vertical = 5.dp)
        ) {
          T(r.promo, style(12, 0xFFE63946, W700))
        }
      }
      Box(
          Modifier.align(Alignment.TopEnd)
              .padding(top = 10.dp, end = 10.dp)
              .size(34.dp)
              .clip(RoundedCornerShape(17.dp))
              .background(Color.White),
          contentAlignment = Alignment.Center,
      ) {
        T("♡", style(18, 0xFF111111))
      }
    }
    Column(Modifier.padding(12.dp)) {
      Row(
          Modifier.fillMaxWidth(),
          horizontalArrangement = Arrangement.SpaceBetween,
          verticalAlignment = Alignment.CenterVertically,
      ) {
        T(r.name, style(17, 0xFF111111, W600), Modifier.weight(1f).padding(end = 8.dp), maxLines = 1)
        Pill("★ ${r.rating}", 0xFFEEF7EE, 10, style(13, 0xFF1E7B34, W600))
      }
      T(
          "${r.cuisine} · ${r.price} · ${r.reviews} ratings",
          style(13, 0xFF6B6B6B),
          Modifier.padding(top = 4.dp),
      )
      Row(
          Modifier.fillMaxWidth(),
          horizontalArrangement = Arrangement.SpaceBetween,
          verticalAlignment = Alignment.CenterVertically,
      ) {
        T("${r.eta} · ${r.distance}", style(13, 0xFF6B6B6B), Modifier.padding(top = 4.dp))
        if (r.freeDelivery) {
          Pill("Free delivery", 0xFFFFF1EC, 8, style(12, 0xFFFF5A3C, W600), Modifier.padding(top = 4.dp))
        }
      }
    }
  }
}

@Composable
private fun TabBar(modifier: Modifier, onReady: (Boolean) -> Unit) {
  Row(
      modifier
          .fillMaxWidth()
          .height(84.dp)
          .background(Color(0xFFFAFAFA))
          .drawBehind { drawRect(Color(0xFFE5E5E5), size = Size(size.width, 1.dp.toPx())) }
          .padding(bottom = 34.dp)
  ) {
    TABS.forEachIndexed { i, (emoji, label) ->
      Column(
          Modifier.weight(1f).fillMaxSize(),
          horizontalAlignment = Alignment.CenterHorizontally,
          verticalArrangement = Arrangement.Center,
      ) {
        T(emoji, style(20, 0xFF000000))
        val m =
            if (i == TABS.size - 1)
                Modifier.padding(top = 2.dp).onGloballyPositioned {
                  onReady(it.size.width > 0 && it.size.height > 0)
                }
            else Modifier.padding(top = 2.dp)
        T(label, if (i == 0) style(11, 0xFFFF5A3C, W600) else style(11, 0xFF8A8A8E), m)
      }
    }
  }
}

@Composable
fun ShopScreen(onReady: (Boolean) -> Unit) {
  Box(Modifier.fillMaxSize().background(Color.White)) {
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(top = 62.dp, bottom = 118.dp)) {
      Header()
      SearchBar()
      Categories()
      Promo()
      SectionHeader("Popular near you")
      for (r in RESTAURANTS) RestaurantCard(r)
    }
    TabBar(Modifier.align(Alignment.BottomStart), onReady)
  }
}
