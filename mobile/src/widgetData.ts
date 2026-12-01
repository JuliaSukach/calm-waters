import { ExtensionStorage } from '@bacons/apple-targets';
import { Platform } from 'react-native';

export const APP_GROUP = 'group.com.juliasukach.calmwaters';

type Slip = { date: string };
type LogEntry = { type: string; outcome?: string };
export type AppState = { start: string; since: string; slips?: Slip[]; world?: string };

const storage = Platform.OS === 'ios' ? new ExtensionStorage(APP_GROUP) : null;

/** Writes the small summary the home-screen widget reads, then asks iOS to redraw it. */
export function updateWidget(state: AppState, log: LogEntry[]) {
  if (!storage) return;
  const payload = {
    start: state.start,
    since: state.since,
    slips: (state.slips ?? []).map((s) => s.date),
    wins: log.filter((e) => e.type === 'urge' && e.outcome !== 'binge').length,
    world: state.world === 'forest' ? 'forest' : 'sea',
  };
  try {
    storage.set('widget', JSON.stringify(payload));
    ExtensionStorage.reloadWidget();
  } catch {
    // Widget storage is unavailable (for example in Expo Go); the app still works.
  }
}
