# Google Cloud: understand what we use, how billing works and what is exposed
**Status:** Backlog
**Priority:** P3
**Cost:** ₹0
**Effort:** ~1 evening (1-2h)

#### Open items
- [ ] **Pramod, when picked up:** open the project picker (All tab) and Billing > Account management in the [console](https://console.cloud.google.com); note how many projects and billing accounts there are
- [ ] **Together, after that:** walk through the checklist below and fill in the answers
- [ ] **Pramod, last:** decide which projects, keys and clients to shut down

**Why:** user, 2026-12-29: "I also want to understand more on google cloud projects. keep this in backlog to understand how we are using google cloud, how billing work, is auto debit allowed, what data is exposed etc."
**State:** docs read 2026-12-29, one billing account, closed, ₹0 in the last 30 days (user, 2026-12-29); the rest not looked at yet. Not blocked, just not urgent.

#### What we know
- **One project exists,** made in June 2026 so rclone could copy Google Photos to Immich.
- **No longer used that way:** the photos came in through Google Takeout files. The project's OAuth client was deleted and rclone's Google remote removed on 2026-12-29.
- **The project was kept** so the client can be restored for 30 days, to about 2027-01-28 ([Google: restore a client](https://support.google.com/cloud/answer/15549257)).
- **No other use found** of that client on xero, in Home Assistant or on the Pi. Backups go to Dropbox and AWS S3.
- **Not known:** other projects, saved payment methods, enabled APIs, other keys, clients or service accounts, who has access.

#### Short answers from Google's docs
| Question | Answer |
|---|---|
| Can Google charge automatically? | **Yes, if a paid billing account is linked.** The default type (Postpay) charges the saved payment method by itself, monthly or when costs reach a threshold ([billing cycle](https://docs.cloud.google.com/billing/docs/how-to/billing-cycle), [payment methods](https://docs.cloud.google.com/billing/docs/how-to/payment-methods)) |
| Can a project with no billing account be charged? | **No way found for new usage** (our reading; no page says it in one line). The billing account [defines who pays](https://docs.cloud.google.com/billing/docs/concepts); without one, Cloud and Maps services don't run, and Firebase and AI Studio fall back to their free tier. Costs from before an unlink are [still owed](https://docs.cloud.google.com/billing/docs/how-to/modify-project) |
| Does India block auto debit? | **No, it limits it.** Card auto-charges need an e-mandate, and banks may decline those over ₹15,000; then you pay by hand ([Google Pay India](https://support.google.com/pay/india/answer/11040246)). UPI can also be set up [for automatic payments](https://docs.cloud.google.com/billing/docs/resources/upi-payment-india), described there for organizations |
| Can we pay by hand only? | Manual and early payments are possible, but they do not turn auto-charging off. **Not verified:** whether a new Indian account can be Prepay only. Prepay charges automatically only if auto-reload is on |
| Does the free trial turn into a bill? | **Not by itself.** $300 for 90 days, payment method required. If not upgraded, the account closes, resources stop and are deleted after 30 more days. After a manual upgrade, usage beyond the credit and free limits is charged ([free trial](https://docs.cloud.google.com/free/docs/free-cloud-features)) |
| Does a budget stop spending? | **An alerts-only budget does not,** it sends emails ([budgets](https://docs.cloud.google.com/billing/docs/how-to/budgets)). The newer [spend cap budget](https://docs.cloud.google.com/billing/docs/how-to/budgets-spend-caps) pauses a service, but only a few (Gemini API, Agent Platform, Cloud Run, Cloud Run functions), one project and service each, and not instantly: any overrun is billed |

- **Google's pages disagree on the RBI limit:** ₹15,000 on the two payment pages, ₹5,000 on [Resolve billing issues](https://docs.cloud.google.com/billing/docs/how-to/resolve-issues). RBI's own rules were not checked.
- **A declined charge is not a spending limit:** the money is still owed.

#### Checklist for the console
| # | Look at | Question | Answer |
|---|---|---|---|
| 1 | Project picker, All tab; repeat for each Google account | Which projects exist, and what is each for? | |
| 2 | Billing > Account management ([linked projects](https://docs.cloud.google.com/billing/docs/how-to/view-linked)) | Is there a billing account? Free trial or paid? Which projects are linked? | **One, Closed,** ₹0 in the last 30 days (user, 2026-12-29). Still to check: any balance or past charge, linked projects, other Google accounts |
| 3 | Billing > Payment method, Transactions | Is a card or UPI saved? Any past charge? Is auto-reload on? | |
| 4 | Billing > Budgets & alerts | If billing is on: is there a small alert, and does a spend cap fit? | |
| 5 | APIs & Services > Enabled APIs | What is on, and does anything need it? | |
| 6 | APIs & Services > Credentials | Which API keys and OAuth clients exist? Are the keys restricted? | |
| 7 | IAM & Admin > IAM, Service Accounts | Who has access? Any service account keys? | |
| 8 | Google Auth Platform > Audience | Testing or In production? Who are the test users? | |
| 9 | Google Account > [Third-party connections](https://myaccount.google.com/connections) | Which apps can read the account's own data? | |

Menu names are from memory and may have moved.

#### What each thing can expose
| Thing | What it opens |
|---|---|
| Project | Whatever is stored in it, to the people and service accounts listed in IAM |
| OAuth client | Nothing by itself. An app using it gets the data a user agreed to share (the [scopes](https://developers.google.com/identity/protocols/oauth2)), until access is removed or expires |
| Consent screen in Testing | Up to 100 listed test users; their consent [expires after 7 days](https://support.google.com/cloud/answer/15549945) for most scopes. In production: any Google account can be asked |
| Standard API key | Any API that accepts keys, from anywhere, unless restricted; usage counts against [the project's quota and billing](https://docs.cloud.google.com/docs/authentication/api-keys). It does not sign in as a user |
| Service account key | Works [like a password](https://docs.cloud.google.com/iam/docs/best-practices-for-managing-service-account-keys) for that service account, with all its access |

#### What to shut down
- **Suggested order:** unlink billing, delete unused keys and clients, then shut down projects nothing needs.
- **Shutting down a project** makes it unusable at once and disconnects billing. An owner can restore it for 30 days, then it is gone for good ([delete and restore](https://docs.cloud.google.com/resource-manager/docs/delete-restore-projects)).
- **Traps:**
  - Some data, such as Cloud Storage and Pub/Sub, can go sooner than 30 days.
  - Charges can continue until the billing cycle ends, so Google says to disable billing first.
  - A restored project needs billing linked again by hand.
- **The June project** is the first candidate, once we are sure the old client is not needed back.
- **Never commit** project IDs, client IDs, emails or keys here; this repo is public.

#### Log
- 2026-12-29: billing page checked by the user: empty with the default filter; cleared, it shows one closed account with ₹0 spend.
