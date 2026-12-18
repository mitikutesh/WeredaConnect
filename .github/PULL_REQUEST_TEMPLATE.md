# Pull Request

## Description
<!-- Provide a brief description of the changes in this PR -->

<!-- Risk tier (.ai/risk-tiers.md): T0 docs/deps, T1 tests/l10n/small UI,
     T2 features, T3 money/auth/role visibility/sync/infra/guardrails.
     Write T0 to T3 after the colon to have the factory/risk-tier check
     compare it with the computed tier: the check fails when it is lower.
     Left empty, the PR is only labeled. -->
Declared-Tier:

## Type of Change
<!-- Mark the relevant option with an 'x' -->

- [ ] 🐛 Bug fix (non-breaking change which fixes an issue)
- [ ] ✨ New feature (non-breaking change which adds functionality)
- [ ] 💥 Breaking change (fix or feature that would cause existing functionality to not work as expected)
- [ ] 📝 Documentation update
- [ ] 🔧 Configuration change
- [ ] ♻️ Code refactoring
- [ ] ✅ Test addition or update
- [ ] 🚀 Performance improvement

## Changes Made
<!-- List the main changes in this PR -->

-
-
-

## Related Issues
<!-- Link to related issues using #issue_number -->

Closes #

## Testing
<!-- Describe the tests you ran and how to reproduce them -->

### Test Coverage
- [ ] Unit tests added/updated
- [ ] Integration tests added/updated
- [ ] E2E tests added/updated
- [ ] Manual testing completed

### Test Results
<!-- Paste test results or screenshots -->

```
# Test output here
```

## Checklist
<!-- Mark completed items with an 'x' -->

- [ ] My code follows the project's coding standards (`.ai/standards.md`)
- [ ] I have performed a self-review of my code
- [ ] I have commented my code, particularly in hard-to-understand areas
- [ ] I have made corresponding changes to the documentation
- [ ] My changes generate no new warnings
- [ ] I have added tests that prove my fix is effective or that my feature works
- [ ] New and existing unit tests pass locally with my changes
- [ ] Any dependent changes have been merged and published

## Ethiopian Context Considerations
<!-- For WeredaConnect-specific changes -->

- [ ] Works offline (offline-first architecture)
- [ ] Tested on low-end devices (2GB RAM, Android 8+)
- [ ] Optimized for 3G/intermittent connectivity
- [ ] Localized for Amharic, Afan Oromo, and English
- [ ] Minimizes data usage (expensive mobile data)
- [ ] Follows cultural/UX patterns for rural users

## Screenshots/Videos
<!-- If applicable, add screenshots or videos to demonstrate the changes -->

## Additional Notes
<!-- Add any additional context or notes for reviewers -->

---

**Reviewer Guidelines:**
1. Check that all CI/CD workflows pass
2. Verify code coverage meets targets (>80% core logic, >70% UI)
3. Ensure offline-first functionality is maintained
4. Validate localization for all three languages
5. Test on low-end device emulator if UI changes
