# Commercial portfolios from 100 properties

The public route is [the 100+ enquiry form](https://commercial.propertycare360.co.uk/large-portfolios.html). The [Commercial administrator portal](https://propertycare360-commercial.onrender.com/) shows open and handled enquiries under **100+ property enquiries**. Refresh to check for new entries. The enquiry reference is the first eight characters of its ID. Contact details stay in the operator inbox. It does not send an email, take payment, issue a quote, grant access or add a contact to a marketing list.

## Triage

- At exactly 100 units the published self-service plans are also available. The existing UK software total is £79 per month.
- For Cornwall maintenance, assess capacity, servicing, travel and the agreed shared call-out allowance separately. An enquiry gives no entitlement to attendance.
- For UK software, confirm the unit count, sites and the person who will manage reports. Their team arranges repairs. The individually agreed setup supports 101 through 2,000 properties for a new software business. Enquiries above 2,000 remain open for separate technical review.
- Confirm pricing and terms with the business and verify payment before activating. There is no default large-portfolio price, Stripe checkout, renewal billing or automatic customer notification for this route.

## Provisioning the agreed UK account

1. Have the manager verify their email and create an empty [UK software business](https://propertycare360-commercial.onrender.com/?customer=1&software=1). Stop before saving any units. Existing businesses with properties or billing history need a separately reviewed migration.
2. Match the verified manager and exact Commercial organisation ID to the agreement. A trusted Commercial database administrator runs the following parameterised statement inside a transaction. Use the unique signed agreement reference and actual timestamps. Check the result before committing. The website cannot call this function.

    SELECT pc360_portfolios.provision(
      $1::uuid, $2::int, $3::text,
      $4::timestamptz, $5::timestamptz, $6::timestamptz
    );

The six values are organisation ID, agreed unit count, agreement reference, acceptance timestamp, payment verification timestamp and end of paid access.

3. Refresh the manager portal. Choose the unit type and paste a single column of unique public names or generate a numbered list. Include park names where labels repeat. Leave out addresses, access codes and guest details. The first import must match the agreed count. Repeating an identical submission is safe. Changes to the portfolio require review.
4. Create a site QR directory. Search narrows the property list and **Use unit names for all matches** includes matching units across pages. Pick individual locations or groups per site. Review public labels and the alert recipient before saving. Anyone with that site's QR link can see those public labels. Print posters in groups of 50 for large sites. Check the first and last codes.
5. The nominated manager handles reports in the inbox. Verify a site-specific report with their permission before roll-out. The existing submission limits include 60 reports per site per ten minutes, 300 per site per day and six per property in ten minutes. Check expected peaks before making service commitments.
6. Review the paid-through date manually before renewal. A trusted administrator records verified renewals against the same agreement and closes revoked agreements using revoked_at. Expired or revoked access stops new reports. Mark the original enquiry handled separately.

## Checks and rollback

Run tests/large-software.sql and tests/large-roles.sql in the Commercial staging project only. Both use rollback transactions and synthetic users. Run tests/large-software.py with CHROMIUM_PATH and GUEST_PAGE pointing at Chromium and the matching website branch's public/commercial-website/guest/index.html. All browser network calls are intercepted. The SQL tests exercise real database access controls and guest report processing separately. No payment, real customer, guest email or native app release is involved.

Before the first activation, the operator inbox release can be restored independently by reverting the portal change. Leave the protected tables in place. If any agreements have been activated, preserve all allocations and review impact before a rollback. Restoring the prior client alone would hide the large-portfolio workflow. Do not deactivate businesses to troubleshoot the public form.
