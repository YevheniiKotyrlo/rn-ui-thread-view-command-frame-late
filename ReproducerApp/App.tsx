/**
 * A ScrollView ("scroller") with rows to scroll through, and a red bar ("marker") beside it.
 * MainActivity.kt scrolls the ScrollView from a UI-thread frame callback and moves the bar by the
 * same offset in the same callback, so the bar stays on row 0's top edge while the two move in step.
 *
 * @format
 */

import { ScrollView, StyleSheet, Text, View } from 'react-native';

const ROWS = Array.from({ length: 200 }, (_, index) => index);

function App() {
  return (
    <View style={styles.screen}>
      <View style={styles.frame}>
        <ScrollView
          nativeID="scroller"
          showsVerticalScrollIndicator={false}
          style={styles.scroller}>
          {ROWS.map(row => (
            <View key={row} style={row % 2 === 0 ? styles.row : styles.oddRow}>
              <Text style={styles.label}>{`Row ${row}`}</Text>
            </View>
          ))}
        </ScrollView>
        <View nativeID="marker" style={styles.marker} />
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, paddingTop: 96, paddingHorizontal: 24, backgroundColor: 'white' },
  frame: { flex: 1, flexDirection: 'row' },
  scroller: { flex: 1 },
  row: { height: 48, justifyContent: 'center', backgroundColor: '#ddd' },
  oddRow: { height: 48, justifyContent: 'center', backgroundColor: '#eee' },
  label: { fontSize: 18, color: 'black', paddingLeft: 12 },
  marker: { width: 12, height: 4, backgroundColor: 'red' },
});

export default App;
