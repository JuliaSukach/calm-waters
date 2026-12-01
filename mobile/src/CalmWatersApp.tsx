import AsyncStorage from '@react-native-async-storage/async-storage';
import * as Linking from 'expo-linking';
import { StatusBar } from 'expo-status-bar';
import { useEffect, useRef, useState } from 'react';
import { AppState, Share, StyleSheet, View } from 'react-native';
import { WebView } from 'react-native-webview';
import type {
  WebViewMessageEvent,
  WebViewNavigation,
  WebViewOpenWindowEvent,
} from 'react-native-webview/lib/WebViewTypes';

import html from './webHtml';
import * as health from './health';
import { updateWidget, type AppState as CWState } from './widgetData';

const STORE_KEY = 'calm-waters-data';
const BASE_URL = 'https://calmwaters.app/';
const SEA = '#12505c';

type Saved = { state: CWState; log: { type: string; outcome?: string }[] };
type Message =
  | ({ type: 'save' } & Saved)
  | { type: 'export'; filename: string; json: string }
  | { type: 'health-connect' }
  | { type: 'health-disconnect' };

const wantsUrge = (url: string | null) => !!url && Linking.parse(url).hostname === 'urge';

export default function CalmWatersApp() {
  const [boot, setBoot] = useState<{ saved: string | null; urge: boolean } | null>(null);
  // The published WebView type is a function component without a `ref` prop, so the ref is passed untyped below.
  const web = useRef<{ injectJavaScript: (script: string) => void } | null>(null);
  const url = Linking.useLinkingURL();
  const seenUrl = useRef<string | null>(null);

  // Load the saved data and the launch link before showing the app.
  useEffect(() => {
    (async () => {
      const [saved, initial] = await Promise.all([
        AsyncStorage.getItem(STORE_KEY).catch(() => null),
        Linking.getInitialURL().catch(() => null),
      ]);
      seenUrl.current = initial;
      if (saved) {
        try {
          const s = JSON.parse(saved) as Saved;
          updateWidget(s.state, s.log);
        } catch {}
      }
      setBoot({ saved, urge: wantsUrge(initial) });
    })();
  }, []);

  // Meal timing from Apple Health goes to the page as a summary only (no calorie numbers).
  const sendHealth = async () => {
    const sum = await health.summary().catch(() => null);
    if (sum) web.current?.injectJavaScript(`window.cwHealth&&window.cwHealth(${JSON.stringify(sum)});true;`);
  };
  useEffect(() => {
    const sub = AppState.addEventListener('change', (s) => {
      if (s !== 'active') return;
      sendHealth();
      // A new day may have started while the app was in the background: refresh the widget too.
      AsyncStorage.getItem(STORE_KEY)
        .then((saved) => {
          if (!saved) return;
          const d = JSON.parse(saved) as Saved;
          updateWidget(d.state, d.log);
        })
        .catch(() => {});
    });
    return () => sub.remove();
  }, []);

  // A widget tap while the app is already open.
  useEffect(() => {
    if (!boot || !url || url === seenUrl.current) return;
    seenUrl.current = url;
    if (wantsUrge(url)) web.current?.injectJavaScript('window.cwStartUrge&&window.cwStartUrge();true;');
  }, [url, boot]);

  if (!boot) return <View style={styles.root} />;

  // Seed the page's storage from the native copy, which survives app updates.
  let seed = 'window.__CW_NATIVE=1;';
  if (boot.urge) seed += 'window.__CW_OPEN_URGE=1;';
  if (boot.saved) {
    seed += `try{var d=${JSON.stringify(boot.saved)};var p=JSON.parse(d);localStorage.setItem('cw-state',JSON.stringify(p.state));localStorage.setItem('cw-log',JSON.stringify(p.log||[]));}catch(e){}`;
  }
  seed += 'true;';

  const onMessage = async (e: WebViewMessageEvent) => {
    let msg: Message;
    try {
      msg = JSON.parse(e.nativeEvent.data);
    } catch {
      return;
    }
    if (msg.type === 'save') {
      const data: Saved = { state: msg.state, log: msg.log ?? [] };
      await AsyncStorage.setItem(STORE_KEY, JSON.stringify(data)).catch(() => {});
      updateWidget(data.state, data.log);
    } else if (msg.type === 'export') {
      Share.share({ title: msg.filename, message: msg.json }).catch(() => {});
    } else if (msg.type === 'health-connect') {
      await health.connect();
      sendHealth();
    } else if (msg.type === 'health-disconnect') {
      await health.disconnect();
      sendHealth();
    }
  };

  const openOutside = (target: string) => {
    if (/^https?:/.test(target) && !target.startsWith(BASE_URL)) {
      Linking.openURL(target).catch(() => {});
      return true;
    }
    return false;
  };

  return (
    <View style={styles.root}>
      <StatusBar style="light" />
      <WebView
        {...({ ref: web } as object)}
        style={styles.web}
        source={{ html, baseUrl: BASE_URL }}
        originWhitelist={['*']}
        injectedJavaScriptBeforeContentLoaded={seed}
        onMessage={onMessage}
        onLoadEnd={sendHealth}
        onShouldStartLoadWithRequest={(req: WebViewNavigation) => !openOutside(req.url)}
        onOpenWindow={(e: WebViewOpenWindowEvent) => openOutside(e.nativeEvent.targetUrl)}
        setSupportMultipleWindows={false}
        contentInsetAdjustmentBehavior="never"
        automaticallyAdjustContentInsets={false}
        bounces={false}
        allowsBackForwardNavigationGestures={false}
        keyboardDisplayRequiresUserAction={false}
        mediaPlaybackRequiresUserAction
        webviewDebuggingEnabled={__DEV__}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: SEA },
  web: { flex: 1, backgroundColor: SEA },
});
