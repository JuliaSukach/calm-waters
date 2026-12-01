import AsyncStorage from '@react-native-async-storage/async-storage';
import { Platform } from 'react-native';

// Reads meal timing from Apple Health (for example what FatSecret logs) and boils it down to a
// summary for the risk note. Read-only. Calorie numbers never leave this file: the web app only
// gets the time of the last meal and today's intake as a ratio of the user's own usual day.

const CONNECTED_KEY = 'calm-waters-health';
const ENERGY = 'HKQuantityTypeIdentifierDietaryEnergyConsumed' as const;
const DAY = 864e5;

export type HealthSummary = {
  connected: boolean;
  hasData: boolean;
  lastMealAt: number | null;   // ms since 1970
  todayVsUsual: number | null; // today's intake so far ÷ usual intake by this time of day (null if not enough history)
};

type HK = typeof import('@kingstinct/react-native-healthkit');
let hk: HK | null = null;
function healthkit(): HK | null {
  if (Platform.OS !== 'ios') return null;
  if (!hk) {
    try {
      hk = require('@kingstinct/react-native-healthkit') as HK;
    } catch {
      return null;
    }
  }
  try {
    return hk.isHealthDataAvailable() ? hk : null;
  } catch {
    return null;
  }
}

export const isConnected = async () => (await AsyncStorage.getItem(CONNECTED_KEY).catch(() => null)) === '1';

/** Shows the iOS permission sheet (only the first time) and remembers that the user opted in. */
export async function connect(): Promise<boolean> {
  const h = healthkit();
  if (!h) return false;
  try {
    await h.requestAuthorization({ toRead: [ENERGY] });
    await AsyncStorage.setItem(CONNECTED_KEY, '1');
    return true;
  } catch {
    return false;
  }
}

export async function disconnect() {
  await AsyncStorage.removeItem(CONNECTED_KEY).catch(() => {});
}

const startOfDay = (t: number) => {
  const d = new Date(t);
  d.setHours(0, 0, 0, 0);
  return d.getTime();
};

export async function summary(now = Date.now()): Promise<HealthSummary> {
  const none: HealthSummary = { connected: false, hasData: false, lastMealAt: null, todayVsUsual: null };
  if (!(await isConnected())) return none;
  const h = healthkit();
  if (!h) return none;
  let samples: readonly { startDate: Date; quantity: number }[] = [];
  try {
    samples = await h.queryQuantitySamples(ENERGY, {
      limit: 0,
      unit: 'kcal',
      ascending: true,
      filter: { date: { startDate: new Date(startOfDay(now) - 14 * DAY), endDate: new Date(now) } },
    });
  } catch {
    // iOS hides whether read access was denied; denied looks like no data.
    return { ...none, connected: true };
  }
  if (!samples.length) return { ...none, connected: true };

  const today = startOfDay(now);
  const sinceMidnight = now - today;
  let lastMealAt = 0;
  let todaySoFar = 0;
  const byDay = new Map<number, number>(); // earlier days: intake up to the same time of day
  for (const s of samples) {
    const t = new Date(s.startDate).getTime();
    if (t > now) continue;
    lastMealAt = Math.max(lastMealAt, t);
    const day = startOfDay(t);
    if (day === today) {
      todaySoFar += s.quantity;
    } else if (t - day <= sinceMidnight) {
      byDay.set(day, (byDay.get(day) ?? 0) + s.quantity);
    } else if (!byDay.has(day)) {
      byDay.set(day, 0);
    }
  }
  // Need a few logged days before "usual" means anything; compare with the median day.
  const usual = [...byDay.values()].sort((a, b) => a - b);
  const median = usual.length >= 3 ? usual[Math.floor(usual.length / 2)] : 0;
  return {
    connected: true,
    hasData: true,
    lastMealAt: lastMealAt || null,
    todayVsUsual: median > 0 ? Math.round((todaySoFar / median) * 100) / 100 : null,
  };
}
