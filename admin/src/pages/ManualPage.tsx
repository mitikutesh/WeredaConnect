import { useEffect, useMemo, useRef } from "react";
import type { ReactNode } from "react";
import { Link, useLocation, useParams } from "react-router";
import Markdown, { type Components } from "react-markdown";
import remarkGfm from "remark-gfm";
import { Card } from "@/components/ui/Card";
import { useLocale } from "@/hooks/useLocale";
import { useManualChapter, useManualChapters } from "@/hooks/useQuery";
import { MANUAL_DEFAULT_SLUG, manualPath, rehypeHeadingIds, resolveManualLink } from "@/lib/manual";

/* The administrator manual, read from GET /admin/manual/{slug} (admin group only). The text is never
 * part of this bundle: the console is a public site and the manual holds fraud rules and limits. */

const remarkPlugins = [remarkGfm];
const rehypePlugins = [rehypeHeadingIds];

/** The markdown elements in the console's look. `slug` is the open page, for its relative links. */
function markdownComponents(slug: string): Components {
  return {
    h1: ({ children, id }) => (
      <h1 id={id} className="mb-4 scroll-mt-4 text-[24px] font-extrabold leading-tight tracking-[-0.02em]">{children}</h1>
    ),
    h2: ({ children, id }) => (
      <h2 id={id} className="mb-3 mt-8 scroll-mt-4 border-t border-line pt-6 text-[19px] font-extrabold leading-snug">{children}</h2>
    ),
    h3: ({ children, id }) => (
      <h3 id={id} className="mb-2 mt-6 scroll-mt-4 text-[16px] font-extrabold">{children}</h3>
    ),
    h4: ({ children, id }) => (
      <h4 id={id} className="mb-2 mt-5 scroll-mt-4 text-sm font-extrabold">{children}</h4>
    ),
    p: ({ children }) => <p className="my-3 text-sm leading-relaxed">{children}</p>,
    ul: ({ children }) => <ul className="my-3 list-disc space-y-1 pl-6 text-sm leading-relaxed">{children}</ul>,
    ol: ({ children }) => <ol className="my-3 list-decimal space-y-1 pl-6 text-sm leading-relaxed">{children}</ol>,
    blockquote: ({ children }) => (
      <blockquote className="my-4 rounded-[10px] bg-sand px-4 py-1 text-ink-soft">{children}</blockquote>
    ),
    hr: () => <hr className="my-6 border-line" />,
    code: ({ children }) => (
      <code className="rounded bg-paper px-1 py-0.5 font-mono text-[0.85em] break-words">{children}</code>
    ),
    pre: ({ children }) => (
      <pre className="my-4 overflow-x-auto rounded-[10px] border border-line bg-paper p-4 text-[13px] leading-relaxed [&_code]:bg-transparent [&_code]:p-0 [&_code]:break-normal">
        {children}
      </pre>
    ),
    // A wide table scrolls inside its own box, so the page itself never scrolls sideways on a phone.
    table: ({ children }) => (
      <div className="my-4 overflow-x-auto rounded-[10px] border border-line" tabIndex={0}>
        <table className="w-full min-w-[32rem] border-collapse text-left text-sm">{children}</table>
      </div>
    ),
    thead: ({ children }) => <thead className="bg-paper">{children}</thead>,
    th: ({ children }) => <th className="border-b border-line px-3 py-2 align-top font-bold">{children}</th>,
    td: ({ children }) => <td className="border-b border-track px-3 py-2 align-top">{children}</td>,
    a: ({ href, children }) => <ManualAnchor href={href} slug={slug}>{children}</ManualAnchor>,
  };
}

const linkClass = "font-semibold text-ink underline decoration-field underline-offset-2 hover:decoration-ink";

function ManualAnchor({ href, slug, children }: { href?: string; slug: string; children?: ReactNode }) {
  const link = resolveManualLink(href, slug);
  if (link.kind === "internal") {
    return <Link to={link.to} className={linkClass}>{children}</Link>;
  }
  if (link.kind === "external") {
    return <a href={link.href} target="_blank" rel="noopener noreferrer" className={linkClass}>{children}</a>;
  }
  // A file the console does not serve (source code, the OpenAPI file): the words, without a dead link.
  return <span>{children}</span>;
}

export function ManualPage() {
  const { t, locale } = useLocale();
  const { slug = MANUAL_DEFAULT_SLUG } = useParams<{ slug: string }>();
  const { hash, key } = useLocation();
  const chapters = useManualChapters();
  const chapter = useManualChapter(slug);
  const articleRef = useRef<HTMLElement>(null);
  const components = useMemo(() => markdownComponents(slug), [slug]);
  const markdown = chapter.data?.markdown;

  // Once the chapter is on the page: go to the anchor of the address, else to the chapter's top.
  useEffect(() => {
    if (markdown === undefined) return;
    let anchor = hash.slice(1);
    try {
      anchor = decodeURIComponent(anchor);
    } catch {
      // A malformed escape in the address: look for the id as it was written.
    }
    const target = (anchor && document.getElementById(anchor)) || articleRef.current;
    target?.scrollIntoView?.({ block: "start" });
  }, [markdown, slug, hash, key]);

  const notFound = (chapter.error as { status?: number } | null)?.status === 404;

  return (
    <div>
      <h2 className="text-[28px] font-extrabold leading-tight tracking-[-0.03em]">{t("manual.title")}</h2>
      {locale !== "en" && <p className="mt-1 text-sm text-slate">{t("manual.englishOnly")}</p>}

      <div className="mt-6 grid grid-cols-1 items-start gap-6 lg:grid-cols-[17rem_minmax(0,1fr)]">
        <nav aria-label={t("manual.chapters")} className="min-w-0 lg:sticky lg:top-0">
          <h3 className="mb-2 text-[13px] font-extrabold uppercase tracking-wide text-slate">{t("manual.chapters")}</h3>
          {chapters.isLoading && <div className="text-sm text-slate">{t("common.loading")}</div>}
          {chapters.isError && (
            <div role="alert" className="rounded-[10px] border border-danger/30 bg-danger-tint px-4 py-2 text-sm text-danger">
              {t("manual.loadFailed")}
            </div>
          )}
          {chapters.data && (
            <ul className="flex gap-2 overflow-x-auto pb-2 lg:block lg:space-y-1 lg:overflow-visible lg:pb-0">
              {chapters.data.chapters.map((c) => (
                <li key={c.slug} className="shrink-0">
                  <Link
                    to={manualPath(c.slug)}
                    aria-current={c.slug === slug ? "page" : undefined}
                    className={`flex min-h-11 items-center whitespace-nowrap rounded-[10px] px-3.5 text-sm transition-colors lg:whitespace-normal lg:py-2 ${
                      c.slug === slug ? "bg-ink font-bold text-white" : "font-semibold text-ink-soft hover:bg-paper"
                    }`}
                  >
                    {c.title}
                  </Link>
                </li>
              ))}
            </ul>
          )}
        </nav>

        <Card className="min-w-0">
          <article ref={articleRef} aria-busy={chapter.isLoading} className="scroll-mt-4">
            {chapter.isLoading && <div className="text-slate">{t("common.loading")}</div>}
            {chapter.isError && (
              <div>
                <div role="alert" className="rounded-[10px] border border-danger/30 bg-danger-tint px-4 py-2 text-sm text-danger">
                  {notFound ? t("manual.notFound") : t("manual.chapterLoadFailed")}
                </div>
                {notFound && (
                  <Link to={manualPath(MANUAL_DEFAULT_SLUG)} className={`mt-4 inline-block text-sm ${linkClass}`}>
                    {t("manual.backToContents")}
                  </Link>
                )}
              </div>
            )}
            {markdown !== undefined && (
              <Markdown remarkPlugins={remarkPlugins} rehypePlugins={rehypePlugins} components={components}>
                {markdown}
              </Markdown>
            )}
          </article>
        </Card>
      </div>
    </div>
  );
}
