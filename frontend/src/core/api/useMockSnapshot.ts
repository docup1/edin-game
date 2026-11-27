import { useSyncExternalStore } from 'react';
import { mockApi } from './mock';
export function useMockSnapshot() {
  return useSyncExternalStore(mockApi.subscribe, mockApi.getSnapshot, mockApi.getSnapshot);
}
