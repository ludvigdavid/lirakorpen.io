export function Logo({ className }: { className?: string }) {
  return (
    <svg viewBox="0 0 32 32" className={className} aria-hidden="true">
      <rect width="32" height="32" rx="9" fill="#25b06d" />
      <circle cx="16" cy="16" r="9" fill="#fff" />
      <path d="M16 11.2l4.3 3.1-1.6 5h-5.4l-1.6-5z" fill="#10412e" />
      <path
        d="M16 7v4.2M20.3 14.3l4.3-1.4M18.7 19.3l2.6 3.6M13.3 19.3l-2.6 3.6M11.7 14.3l-4.3-1.4"
        stroke="#10412e"
        strokeWidth="1.2"
        fill="none"
      />
    </svg>
  );
}
