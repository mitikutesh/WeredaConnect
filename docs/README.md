# WeredaConnect Documentation

## Start Here

| Goal | Documentation |
|------|---------------|
| **Understand the product (PRD v3)** | [Project Background](./project-background.md) |
| **Transaction flow details** | [Transaction Flow](../specs/transaction-flow.md) |
| **Ethiopian context** | [Local Reality](./local_reality/README.md) |
| **Product roadmap** | [Roadmap](../specs/features/ROADMAP.md) |

## Manuals

| Reader | Manual |
|------|-------|
| **Administrators** | [Administrator manual](./manual/admin/index.md): how the platform behaves, every rule with its numbers, the admin console, operations |
| **Farmers, truckers, buyers** | [User manual](./manual/user/index.md): also shown in the app under Profile > Help |
| **Developers** | [API reference](./manual/api/index.md): OpenAPI file, endpoint tables, sync operations |
| **Lite release (`release/lite`, WC-281)** | [Lite manual](./manual/lite/index.md): user guide, admin guide and API differences for the release with no Fayda, no escrow and no payments |
| **Building the manual** | [Manual README](./manual/README.md) |

## Developer Guides

| Goal | Documentation |
|------|---------------|
| **Set up dev environment** | [Getting Started](./developer/getting-started.md) |
| **Day-to-day development** | [Development Workflow](./developer/dev-workflow.md) |
| **Learn the API** | [API Reference](./manual/api/index.md) |
| **Write and run tests** | [Testing Guidelines](./developer/testing-guidelines.md) |
| **Deploy to AWS** | [Deployment Guide](./developer/deployment.md) |
| **E2E local testing** | [E2E Local Testing](./developer/e2e-local-testing.md) |
| **Android emulation** | [Android Emulation](./developer/android-emulation.md) |

## Architecture & Design

| Goal | Documentation |
|------|---------------|
| **System architecture** | [System Architecture](./architecture/system-architecture.md) |
| **Data flow (offline-first)** | [Data Flow](./architecture/data-flow.md) |
| **Escrow architecture** | [Escrow Architecture](./architecture/f13-mobile-escrow-architecture.md) |
| **API contracts** | [Contracts](../specs/contracts/) |
| **Architecture decisions** | [ADRs](../specs/decisions/) |

## Security & QA

| Goal | Documentation |
|------|---------------|
| **Threat model** | [Threat Model](../qa/threat_models/THREAT_MODEL_v1.0.md) |
| **Security audit (Feb 2026)** | [Security Audit](./security/security-audit-2026-02-22.md) |
| **Escrow security** | [Escrow Security](./security/f13-escrow-security-hardening.md) |
| **QA overview** | [QA README](../qa/README.md) |

## UX & Design

| Goal | Documentation |
|------|---------------|
| **Onboarding redesign** | [Onboarding](./ux/onboarding-redesign.md) |
| **UX audit issues** | [UX Audit](./ux/ux-audit-issues.md) |
| **Welcome page** | [Welcome Screen](./ux/welcome-page-improvements.md) |

## Research & Marketing

| Goal | Documentation |
|------|---------------|
| **Feasibility report** | [Feasibility](./Research/Ethiopia_Farming_App_Feasibility_Report.md) |
| **Marketing strategy** | [Marketing](./Research/Marketing_Strategy_Deep_Dive.md) |
| **Ad video script** | [Video Script](./ad-video-script.md) |

## Other

| Goal | Documentation |
|------|---------------|
| **Translation review** | [Afan Oromo Review](./l10n/translation-review-needed.md) |
| **2GB RAM optimization** | [Quick Reference](./mobile/optimization/QUICK_REFERENCE_2GB_RAM.md) |
| **Review fixes checklist** | [Review Fixes](./review/REVIEW-FIXES.md) |

## Directory Structure

```
docs/
├── project-background.md    # Product Requirements Document (start here)
├── ad-video-script.md       # Marketing video script
├── ai-plans/                # AI planning artifacts
├── architecture/            # System design & technical architecture
├── developer/               # Developer guides
├── l10n/                    # Localization review notes
├── manual/                  # Administrator manual, user manual, API reference (OpenAPI)
├── local_reality/           # Ethiopian context & constraints
├── mobile/optimization/     # 2GB RAM optimization guide
├── Research/                # Market research & feasibility
├── review/                  # Active code review fix lists
├── runbooks/                # Operational runbooks
├── screenshots/             # UI screenshots
├── security/                # Security audits & hardening docs
└── ux/                      # UX designs and audit issues
```

---

**Last Updated**: 2026-11-30
