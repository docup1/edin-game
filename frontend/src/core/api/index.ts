// The facade keeps the current in-memory implementation behind the API boundary.
export { mockApi as appApi } from './mock';
export { useMockSnapshot as useApiSnapshot } from './useMockSnapshot';
export { menuTitle } from './mock/fixtures';
