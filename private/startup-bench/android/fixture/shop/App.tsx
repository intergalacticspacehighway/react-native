// Launch benchmark app, React Native version. Same screen as the NitroUI version (nitro/ShopBench/src/App.tsx).
import * as React from 'react';
import {ScrollView, StyleSheet, Text, View} from 'react-native';
import {CATEGORIES, RESTAURANTS, TABS, type Restaurant} from './data';

const TOP = 62; // fixed safe-area values so both apps lay out the same screen
const BOTTOM = 34;

function Header() {
  return (
    <View style={s.header}>
      <View style={s.flex}>
        <Text style={s.caption}>Deliver to</Text>
        <Text style={s.address}>Home · 221B Baker Street ▾</Text>
      </View>
      <View style={s.avatar}>
        <Text style={s.avatarText}>JD</Text>
      </View>
    </View>
  );
}

function SearchBar() {
  return (
    <View style={s.search}>
      <Text style={s.searchIcon}>🔍</Text>
      <Text style={s.searchText}>Search restaurants or dishes</Text>
    </View>
  );
}

function Categories() {
  return (
    <ScrollView
      horizontal
      showsHorizontalScrollIndicator={false}
      contentContainerStyle={s.categories}>
      {CATEGORIES.map(c => (
        <View key={c.id} style={s.category}>
          <View style={[s.categoryIcon, {backgroundColor: c.tint}]}>
            <Text style={s.categoryEmoji}>{c.emoji}</Text>
          </View>
          <Text style={s.categoryLabel}>{c.label}</Text>
        </View>
      ))}
    </ScrollView>
  );
}

function Promo() {
  return (
    <View style={s.promo}>
      <View style={s.flex}>
        <Text style={s.promoTitle}>50% off your first 3 orders</Text>
        <Text style={s.promoBody}>Use code HELLO50 at checkout. Up to $15 per order.</Text>
        <View style={s.promoButton}>
          <Text style={s.promoButtonText}>Order now</Text>
        </View>
      </View>
      <Text style={s.promoEmoji}>🛵</Text>
    </View>
  );
}

function SectionHeader({title}: {title: string}) {
  return (
    <View style={s.sectionHeader}>
      <Text style={s.sectionTitle}>{title}</Text>
      <Text style={s.seeAll}>See all</Text>
    </View>
  );
}

function RestaurantCard({r}: {r: Restaurant}) {
  return (
    <View style={s.card}>
      <View style={[s.cardImage, {backgroundColor: r.tint}]}>
        <Text style={s.cardEmoji}>{r.emoji}</Text>
        {r.promo != null ? (
          <View style={s.badge}>
            <Text style={s.badgeText}>{r.promo}</Text>
          </View>
        ) : null}
        <View style={s.heart}>
          <Text style={s.heartText}>♡</Text>
        </View>
      </View>
      <View style={s.cardBody}>
        <View style={s.row}>
          <Text style={s.cardName} numberOfLines={1}>
            {r.name}
          </Text>
          <View style={s.rating}>
            <Text style={s.ratingText}>★ {r.rating}</Text>
          </View>
        </View>
        <Text style={s.cardMeta}>
          {r.cuisine} · {r.price} · {r.reviews} ratings
        </Text>
        <View style={s.row}>
          <Text style={s.cardMeta}>
            {r.eta} · {r.distance}
          </Text>
          {r.freeDelivery ? (
            <View style={s.free}>
              <Text style={s.freeText}>Free delivery</Text>
            </View>
          ) : null}
        </View>
      </View>
    </View>
  );
}

function TabBar() {
  return (
    <View style={s.tabBar}>
      {TABS.map((t, i) => (
        <View key={t.id} style={s.tab}>
          <Text style={s.tabEmoji}>{t.emoji}</Text>
          <Text testID={i === TABS.length - 1 ? "startup-content" : undefined} style={[s.tabLabel, i === 0 && s.tabLabelActive]}>{t.label}</Text>
        </View>
      ))}
    </View>
  );
}

export default function App(): React.JSX.Element {
  return (
    <View style={s.root}>
      <ScrollView style={s.flex} contentContainerStyle={s.content}>
        <Header />
        <SearchBar />
        <Categories />
        <Promo />
        <SectionHeader title="Popular near you" />
        {RESTAURANTS.map(r => (
          <RestaurantCard key={r.id} r={r} />
        ))}
      </ScrollView>
      <TabBar />
    </View>
  );
}

const s = StyleSheet.create({
  root: {flex: 1, backgroundColor: '#FFFFFF'},
  flex: {flex: 1},
  content: {paddingTop: TOP, paddingBottom: 84 + BOTTOM},
  header: {flexDirection: 'row', alignItems: 'center', paddingHorizontal: 16, paddingBottom: 12},
  caption: {fontSize: 13, color: '#6B6B6B'},
  address: {fontSize: 17, fontWeight: '600', color: '#111111', marginTop: 2},
  avatar: {
    width: 40,
    height: 40,
    borderRadius: 20,
    backgroundColor: '#FF5A3C',
    justifyContent: 'center',
    alignItems: 'center',
  },
  avatarText: {color: '#FFFFFF', fontWeight: '700', fontSize: 15},
  search: {
    flexDirection: 'row',
    alignItems: 'center',
    marginHorizontal: 16,
    paddingHorizontal: 14,
    height: 44,
    borderRadius: 12,
    backgroundColor: '#F2F2F4',
  },
  searchIcon: {fontSize: 15, marginRight: 8},
  searchText: {fontSize: 15, color: '#8A8A8E'},
  categories: {paddingHorizontal: 12, paddingVertical: 16},
  category: {alignItems: 'center', width: 72},
  categoryIcon: {
    width: 56,
    height: 56,
    borderRadius: 28,
    justifyContent: 'center',
    alignItems: 'center',
  },
  categoryEmoji: {fontSize: 26},
  categoryLabel: {fontSize: 12, color: '#333333', marginTop: 6},
  promo: {
    flexDirection: 'row',
    alignItems: 'center',
    marginHorizontal: 16,
    padding: 16,
    borderRadius: 16,
    backgroundColor: '#1F2A44',
  },
  promoTitle: {fontSize: 18, fontWeight: '700', color: '#FFFFFF'},
  promoBody: {fontSize: 13, color: '#C9D1E3', marginTop: 4},
  promoButton: {
    alignSelf: 'flex-start',
    marginTop: 12,
    paddingHorizontal: 14,
    paddingVertical: 8,
    borderRadius: 18,
    backgroundColor: '#FFD166',
  },
  promoButtonText: {fontSize: 14, fontWeight: '600', color: '#1F2A44'},
  promoEmoji: {fontSize: 48, marginLeft: 12},
  sectionHeader: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    alignItems: 'center',
    paddingHorizontal: 16,
    paddingTop: 24,
    paddingBottom: 8,
  },
  sectionTitle: {fontSize: 20, fontWeight: '700', color: '#111111'},
  seeAll: {fontSize: 15, color: '#FF5A3C'},
  card: {
    marginHorizontal: 16,
    marginTop: 12,
    borderRadius: 16,
    backgroundColor: '#FFFFFF',
    borderWidth: 1,
    borderColor: '#ECECEC',
    overflow: 'hidden',
  },
  cardImage: {height: 150, justifyContent: 'center', alignItems: 'center'},
  cardEmoji: {fontSize: 64},
  badge: {
    position: 'absolute',
    top: 12,
    left: 12,
    paddingHorizontal: 10,
    paddingVertical: 5,
    borderRadius: 12,
    backgroundColor: '#FFFFFF',
  },
  badgeText: {fontSize: 12, fontWeight: '700', color: '#E63946'},
  heart: {
    position: 'absolute',
    top: 10,
    right: 10,
    width: 34,
    height: 34,
    borderRadius: 17,
    backgroundColor: '#FFFFFF',
    justifyContent: 'center',
    alignItems: 'center',
  },
  heartText: {fontSize: 18, color: '#111111'},
  cardBody: {padding: 12},
  row: {flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between'},
  cardName: {flex: 1, fontSize: 17, fontWeight: '600', color: '#111111', marginRight: 8},
  rating: {paddingHorizontal: 8, paddingVertical: 3, borderRadius: 10, backgroundColor: '#EEF7EE'},
  ratingText: {fontSize: 13, fontWeight: '600', color: '#1E7B34'},
  cardMeta: {fontSize: 13, color: '#6B6B6B', marginTop: 4},
  free: {paddingHorizontal: 8, paddingVertical: 3, borderRadius: 8, backgroundColor: '#FFF1EC', marginTop: 4},
  freeText: {fontSize: 12, fontWeight: '600', color: '#FF5A3C'},
  tabBar: {
    position: 'absolute',
    left: 0,
    right: 0,
    bottom: 0,
    height: 50 + BOTTOM,
    paddingBottom: BOTTOM,
    flexDirection: 'row',
    backgroundColor: '#FAFAFA',
    borderTopWidth: 1,
    borderTopColor: '#E5E5E5',
  },
  tab: {flex: 1, alignItems: 'center', justifyContent: 'center'},
  tabEmoji: {fontSize: 20},
  tabLabel: {fontSize: 11, color: '#8A8A8E', marginTop: 2},
  tabLabelActive: {color: '#FF5A3C', fontWeight: '600'},
});
