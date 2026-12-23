text = "order-2026-item42"

## regex on left emits text.match, not mapped out yet
# 1. Regex match operator & capture globals ($1, $2, $~)
idx = /order-(\d+)-item(\d+)/ =~ text
raise "Expected match index == 0, got #{idx}" if idx != 0
raise "Expected $1 == '2026', got #{$1}" if $1 != "2026"
raise "Expected $2 == '42', got #{$2}" if $2 != "42"
raise "Expected $~ to be non-nil" if $~ == nil

## regex on left emits text.match, not mapped out yet
# 2. Non-matching regex returns nil
no_match = /xyz-(\d+)/ =~ text
raise "Expected non-matching regex to return nil" if no_match != nil

# 3. String =~ Regex
## idx2 becomes bool atm.
idx2 = "prefix-99" =~ /(\d+)/
## equality int compile error
raise "Expected 'prefix-99' =~ /(\\d+)/ == 7, got #{idx2}" if idx2 != 7
raise "Expected $1 == '99', got #{$1}" if $1 != "99"

puts "test_regex OK"
