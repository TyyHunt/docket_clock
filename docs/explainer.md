# Docket Clock, explained for a regulatory-affairs lead

Docket Clock answers one question: "When is the last moment we can file a comment on this rule, and how sure are we?"

## Why the two websites disagree

When a federal agency such as CMS or FDA proposes a rule, the public gets a window to comment. Two government websites publish the closing time:

- **The Federal Register** prints the official notice. Its text sometimes gives an hour, for example "no later than 5 p.m. Eastern Standard Time on December 15, 2026."
- **Regulations.gov** runs the docket where comments are filed. It stores a closing time for each document in the docket, usually 11:59:59 p.m. Eastern.

The two can disagree. Real records read on November 27, 2026 show three kinds of disagreement:

1. **The hour.** For Federal Register document 2026-21420, the printed notice closes at 5:00 p.m. Eastern on December 15, while Regulations.gov accepts comments until 11:59:59 p.m. Planning against the later time could miss the deadline by seven hours.
2. **The day.** Regulations.gov stores times in UTC, five hours ahead of Eastern in winter, so 11:59:59 p.m. Eastern on December 15 is written as December 16. A spreadsheet that reads the date alone lands one day late.
3. **Several dates in one docket.** FDA docket FDA-2026-D-11783 held one document closing November 27, another closing December 28, an extension notice whose end date fell before its own start date, and two extension requests with no end date at all.

## What Docket Clock does

- Reads both websites every hour for open CMS and FDA comment periods.
- Puts every closing time into Eastern time and keeps the exact wording it came from.
- Sets aside records that cannot be right (an end date before the start date, a duplicate posting, a missing date) and says why.
- Chooses one time per docket to plan against: the earliest closing time that has not passed. When the sources disagree, the earlier one wins, because filing early is always safe and filing late is not.
- Shows the reason for every choice in a "Why this date" panel, with both original values side by side.

## The labels on the board

| Label | Meaning | What to do |
|---|---|---|
| Agreed | Both websites give the same closing time | Plan against it |
| Hour differs | Same day, different hours | Plan against the earlier hour shown |
| Conflict | Different days | Plan against the earlier date and watch for an update |
| One source | Only one website has published it so far | Plan against it; the other usually follows within days |
| No date | No usable closing time yet | Check the docket page on Regulations.gov |
| Closed | Every closing time has passed | Nothing to file |

An amber banner means one website has not answered for three hours. The times shown are still the last good ones, marked "as of", because an older deadline is still the best plan available.

## What it does not do

- It is not legal advice and not an official record. Confirm the deadline on federalregister.gov or regulations.gov before filing.
- It covers CMS and FDA only. Adding an agency is one line of configuration.
- It never reads or stores comments or commenters.
- It does not file comments.

## Where the numbers come from

Every value on the board comes from a stored copy of what the website returned, with the time it was read. Engineers can replay those copies to show exactly what the app saw.
