export function OnlineBadge({ online, lastSeenAt }: { online: boolean; lastSeenAt?: string | null }) {
  if (online) {
    return (
      <span className="inline-flex items-center gap-2 rounded-full bg-success-500/10 px-2.5 py-1 text-xs font-medium text-success-500">
        <span className="relative flex h-2 w-2" aria-hidden="true">
          <span className="absolute inline-flex h-full w-full animate-ping rounded-full bg-success-500 opacity-60" />
          <span className="relative inline-flex h-2 w-2 rounded-full bg-success-500" />
        </span>
        Online
      </span>
    );
  }
  return (
    <span className="inline-flex items-center gap-2 text-xs text-content-tertiary">
      <span className="h-2 w-2 rounded-full bg-border-strong" aria-hidden="true" />
      {lastSeenAt ? `Last seen ${new Date(lastSeenAt).toLocaleString()}` : 'Not used yet'}
    </span>
  );
}
