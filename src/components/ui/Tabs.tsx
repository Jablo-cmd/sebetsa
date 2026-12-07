export interface TabItem<K extends string> {
  key: K;
  label: string;
}

export interface TabsProps<K extends string> {
  tabs: TabItem<K>[];
  activeTab: K;
  onChange: (key: K) => void;
}

/**
 * FND-UX-003: extracted from the identical hand-rolled tab bar that used
 * to live independently in LearnerProfilePage and ParentChildProfilePage
 * (byte-for-byte the same markup/classes in both) — a real duplication
 * this audit flagged, not a speculative one. Generic over the tab-key
 * union so each caller keeps its own exhaustively-checked `TabKey` type;
 * this component only needs to know it's a string.
 *
 * Deliberately keeps the original `aria-current="page"` semantics rather
 * than introducing a full `role="tab"`/`role="tabpanel"` ARIA pattern —
 * that would be a real accessibility change, not a pure extraction, and
 * belongs in its own reviewed pass rather than riding along with a
 * refactor.
 */
export function Tabs<K extends string>({ tabs, activeTab, onChange }: TabsProps<K>) {
  return (
    <div className="inline-flex flex-wrap gap-1 self-start rounded-full bg-surface-sunken p-1">
      {tabs.map((tab) => (
        <button
          key={tab.key}
          type="button"
          onClick={() => onChange(tab.key)}
          aria-current={activeTab === tab.key ? 'page' : undefined}
          className={`focus-ring rounded-full px-4 py-2 text-sm font-medium transition-colors ${
            activeTab === tab.key
              ? 'bg-surface-raised text-content-primary shadow-sm'
              : 'text-content-secondary hover:text-content-primary'
          }`}
        >
          {tab.label}
        </button>
      ))}
    </div>
  );
}
