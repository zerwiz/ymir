import { useEffect, useRef, useState, type ReactNode } from 'react';

/**
 * An inline confirm (the House gate's answer to a modal; docs/design.md §5.1 keeps the stage modal-free).
 *
 * The first button names the action. Pressed, it opens a line in place: the question, a button that restates the
 * action (*Retire “x”*, *Update Codex on heimdall*) and one that keeps things as they are (*Keep it*). The restating
 * button takes the focus, Escape keeps things as they are, and while the action runs its button carries the busy
 * words. The outcome is the caller's to say in its status line.
 *
 * This file exports no `tab`, so the House gate does not draw it as a room.
 */
export function InlineConfirm(props: {
  /** The first button: what the action is, e.g. "Retire this skill". */
  label: string;
  /** The question, in a plain sentence: what will happen and what will not. */
  question: ReactNode;
  /** The button that does it, restating the action and its object. */
  confirm: string;
  /** The button that does not. */
  keep?: string;
  /** Words while it runs, e.g. "Retiring…". */
  busyLabel: string;
  /** The first button's class (danger for a removal). */
  danger?: boolean;
  disabled?: boolean;
  onConfirm: () => Promise<unknown> | void;
}) {
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const yes = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (open) yes.current?.focus();
  }, [open]);
  const cls = `btn${props.danger ? ' house-danger' : ''}`;

  if (!open) {
    return (
      <button className={cls} disabled={props.disabled || busy} onClick={() => setOpen(true)}>
        {props.label}
      </button>
    );
  }
  return (
    <div
      className="house-confirm"
      role="group"
      aria-label={props.label}
      onKeyDown={(e) => {
        if (e.key === 'Escape' && !busy) setOpen(false);
      }}
    >
      <p className="house-confirm-question">{props.question}</p>
      <div className="row house-actions">
        <button
          ref={yes}
          className={cls}
          disabled={busy}
          onClick={async () => {
            setBusy(true);
            try {
              await props.onConfirm();
            } finally {
              setBusy(false);
              setOpen(false);
            }
          }}
        >
          {busy ? props.busyLabel : props.confirm}
        </button>
        <button className="btn" disabled={busy} onClick={() => setOpen(false)}>
          {props.keep ?? 'Keep it'}
        </button>
      </div>
    </div>
  );
}
