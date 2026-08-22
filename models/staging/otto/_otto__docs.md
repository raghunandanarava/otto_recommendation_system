{% docs event_type %}
Type of user interaction, straight from the OTTO tracking data.

| value    | meaning                                            |
|----------|----------------------------------------------------|
| `clicks` | the user viewed an article's product page          |
| `carts`  | the user added the article to their shopping cart  |
| `orders` | the user purchased the article                     |

Defined once here as a **doc block** and reused via `{{ "{{ doc('event_type') }}" }}`
wherever the column appears — single source of truth for documentation.
{% enddocs %}
