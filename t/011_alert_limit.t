use Test::More; # tests => 1;
use strict;
use warnings;

use JSON qw(encode_json);
use Log::Report;
use GADS::Layout;
use GADS::Record;
use GADS::Records;
use GADS::Schema;

use lib 't/lib';
use Test::GADS::DataSheet;

$ENV{GADS_NO_FORK} = 1;

# Tests for alerts on a system with limited views for users

my $data = [
    {
        string1    => 'Foo', # Team of user_normal1
        date1      => '2014-10-10',
    },
    {
        string1    => 'Bar', # Team of other users
        date1      => '2014-10-10',
    },
    {
        string1    => 'Apple',
        date1      => '2015-10-10',
    },
    {
        string1    => 'Pear',
        date1      => '2015-10-10',
    },
];

# Test for the limited view being on both the overall table and directly on the
# user itself
foreach my $type (qw/table user/)
{
    # Users:
    # - normal1 is restricted to specific records
    # - normal2 can always see all records
    # - normal3 can always see all records
    # - normal4 is restricted to other specific records
    my $sheet = Test::GADS::DataSheet->new(
        data                     => $data,
        user_permission_override => 0,
        users_to_create          => [qw/superadmin normal1 normal2 normal3 normal4/],
    );

    my $layout  = $sheet->layout;
    my $columns = $sheet->columns;
    my $schema  = $sheet->schema;
    $sheet->create_records;

    my $string1 = $columns->{string1};

    # View limit that will be used with normal users, but restricted to
    # different records depending on the user's team. This is applied either
    # directly to the user or via the table default, depending on the test.
    # This will apply to user_normal1 and user_normal4.
    my $view_limit_current_team = GADS::View->new(
        name        => 'Limit to view',
        filter      => GADS::Filter->new(
            as_hash => {
                rules     => [{
                    id       => $string1->id,
                    type     => 'string',
                    value    => '[CURUSER.TEAM]',
                    operator => 'equal',
                }],
            },
        ),
        instance_id => $layout->instance_id,
        layout      => $layout,
        schema      => $schema,
        user        => $sheet->user,
        is_admin    => 1,
    );
    $view_limit_current_team->write;

    my $user_normal1 = $sheet->user_normal1;
    my $user_normal2 = $sheet->user_normal2;
    my $user_normal3 = $sheet->user_normal3;
    my $user_normal4 = $sheet->user_normal4;
    if ($type eq 'table')
    {
        # Table itself
        $layout->view_limit_id($view_limit_current_team->id);
        $layout->write;
        # For the whole table test, apply an override to the limited view for
        # the other normal users, so that they can see everything (to duplicate
        # the test for just the user limited view)
        my $user_view_unlimited = GADS::View->new(
            name        => 'Limit view for all records',
            filter      => GADS::Filter->new(
                as_hash => {
                    rules     => [{
                        id       => $layout->column_id->id,
                        type     => 'string',
                        value    => '0',
                        operator => 'greater',
                    }],
                },
            ),
            instance_id => $layout->instance_id,
            layout      => $layout,
            schema      => $schema,
            user        => $sheet->user,
            is_admin    => 1,
        );
        $user_view_unlimited->write;
        $user_normal2->set_view_limits([$user_view_unlimited->id]);
        $user_normal3->set_view_limits([$user_view_unlimited->id]);
    }
    else {
        # Just the users
        $user_normal1->set_view_limits([$view_limit_current_team->id]);
        $user_normal4->set_view_limits([$view_limit_current_team->id]);
    }

    # Check view limit is working for user_normal1
    my $records = GADS::Records->new(
        user    => $user_normal1,
        layout  => $layout,
        schema  => $schema,
    );
    # This is the single record visible as a result of the limited view
    is($records->count, 1, 'Correct number of results when limiting to a view');
    is($records->single->current_id, 1, 'Correct record ID when limiting to a view');

    # And same for user_normal4 (different single record)
    $records = GADS::Records->new(
        user    => $user_normal4,
        layout  => $layout,
        schema  => $schema,
    );

    # This is the single record visible as a result of the limited view
    is($records->count, 1, 'Correct number of results when limiting to a view');
    is($records->single->current_id, 2, 'Correct record ID when limiting to a view for normal user 4');

    # Set up a new view that will be used to send the alerts, showing only
    # records matching a specific date (and only showing the string column)
    my $rules = {
        rules => [{
            id       => $columns->{date1}->id,
            type     => 'date',
            value    => '2014-10-10',
            operator => 'equal',
        }],
    };
    my $view_date_filter = GADS::View->new(
        name        => 'View with alerts',
        filter      => encode_json($rules),
        instance_id => $layout->instance_id,
        layout      => $layout,
        schema      => $schema,
        columns     => [$string1->id],
    );
    $view_date_filter->write;

    # Create alerts that will be common between multiple users (i.e. they are
    # not user-specific, including no view limit requirements)
    my $alert_user2 = GADS::Alert->new(
        user      => $user_normal2,
        layout    => $layout,
        schema    => $schema,
        frequency => 24,
        view_id   => $view_date_filter->id,
    );
    $alert_user2->write;
    my $alert_user3 = GADS::Alert->new(
        user      => $user_normal3,
        layout    => $layout,
        schema    => $schema,
        frequency => 24,
        view_id   => $view_date_filter->id,
    );
    $alert_user3->write;

    # Alert cache for unrestricted users, contains the 2 records of the normal
    # view (not duplicated for both the above user alerts). That is, the 2
    # original records with the date matching 2014-10-10.
    is($schema->resultset('AlertCache')->count, 2, "Correct alert cache");
    is($schema->resultset('AlertSend')->count, 0, "Correct alert send");
    # The alert_cache entry should not contain any user IDs, as it is not
    # specific to any restricted views
    my $no_user_search_count = $schema->resultset('AlertCache')->search({ user_id => undef })->count;
    is($no_user_search_count, 2, "All alert caches have no user");

    # Now create a new record that will match the date of the date view
    my $record = GADS::Record->new(
        user   => $user_normal1,
        layout => $layout,
        schema => $schema,
    );
    $record->initialise;
    $record->fields->{$string1->id}->set_value("Foo2");
    $record->fields->{$columns->{date1}->id}->set_value("2014-10-10");
    $record->write;

    # This new record should also appear in the alert cache of the normal
    # unrestricted user. We now have 3 records with the date 2014-10-10.
    is($schema->resultset('AlertCache')->count, 3, "Correct alert cache");
    # And have no specific user as before. At this point, there are 3 records
    # in the alert cache - all of them are for the generic unrestricted users,
    # none for the limited users.
    $no_user_search_count = $schema->resultset('AlertCache')->search({ user_id => undef })->count;
    is($no_user_search_count, 3, "All alert caches have no user");
    # The new record should have been alerted to both unrestricted users
    my @sends = sort { $a->alert_id <=> $b->alert_id } $schema->resultset('AlertSend')->all;
    is(@sends, 2, "Correct alert send");
    is($sends[0]->alert_id, $alert_user2->id, "Alert sent to first alert");
    is($sends[1]->alert_id, $alert_user3->id, "Alert sent to first alert");
    is($sends[0]->current_id, $record->current_id, "Alert sent to first alert");
    is($sends[1]->current_id, $record->current_id, "Alert sent to first alert");

    # Rewrite the alert to check that a bulk update also results in the same
    my $alert_update = GADS::Alert->new(
        user      => undef,
        layout    => $layout,
        schema    => $schema,
        view_id   => $view_date_filter->id,
    );
    $alert_update->update_cache(all_users => 1);
    is($schema->resultset('AlertCache')->count, 3, "Correct alert cache");
    # Check all still null user ID
    $no_user_search_count = $schema->resultset('AlertCache')->search({ user_id => undef })->count;
    is($no_user_search_count, 3, "All alert caches have no user");

    # Now test that the user with a limited view does not receive alerts for
    # records not in the limited view

    # Remove previous alerts. At this point, there is nothing set regarding
    # alerts.
    $alert_user2->frequency('');
    $alert_user2->write;
    $alert_user3->frequency('');
    $alert_user3->write;
    is($schema->resultset('AlertCache')->count, 0, "Alert cache removed");
    is($schema->resultset('AlertSend')->count, 0, "Alert send removed");

    # Create an alert for the normal user with limited records (only with date
    # equal to 2014-10-10, plus the limit to their team)
    my $alert_user1 = GADS::Alert->new(
        user      => $user_normal1,
        layout    => $layout,
        schema    => $schema,
        frequency => 24,
        view_id   => $view_date_filter->id,
    );
    $alert_user1->write;
    my @alert_cache = $schema->resultset('AlertCache')->all;
    is(@alert_cache, 1, "Correct alert cache for view limit user");
    # This time the alert cache should have the user's id
    is($alert_cache[0]->user_id, $user_normal1->id, "Alert cache specific to restricted user");
    is($schema->resultset('AlertSend')->count, 0, "Correct alert send");

    # At this point, there is one alert cache, which is for the restricted user
    # for one record. Now do the same alert, this time for the restricted user.
    my $alert_user4 = GADS::Alert->new(
        user      => $user_normal4,
        layout    => $layout,
        schema    => $schema,
        frequency => 24,
        view_id   => $view_date_filter->id,
    );
    $alert_user4->write;
    # Now there should be an alert cache for each restricted user (we checked
    # the other one above). At this point there are still a total of 3 records
    # with the matching date 2014-10-10. One of each of these matches one
    # restricted user (by their team). The 3rd does not appear in any alerts.
    is($schema->resultset('AlertCache')->count, 2, "Correct alert cache for view limit user");
    my $specific_cache = $schema->resultset('AlertCache')->search({ user_id => $user_normal4->id })->count;
    is($specific_cache, 1, "Alert cache specific to restricted user");
    is($schema->resultset('AlertSend')->count, 0, "Correct alert send");

    # Now create the same alerts for both unrestricted users.
    $alert_user2 = GADS::Alert->new(
        user      => $user_normal2,
        layout    => $layout,
        schema    => $schema,
        frequency => 24,
        view_id   => $view_date_filter->id,
    );
    $alert_user2->write;
    $alert_user3 = GADS::Alert->new(
        user      => $user_normal3,
        layout    => $layout,
        schema    => $schema,
        frequency => 24,
        view_id   => $view_date_filter->id,
    );
    $alert_user3->write;
    # Now there should be the previous 2 user-specific alert caches, plus 3 new
    # ones for all 3 records for both the unrestricted users.
    # At this point, there are still the 3 records matching the date filter for
    # 2014-10-10.
    is($schema->resultset('AlertCache')->count, 5, "Correct alert cache with alerts for all-access users");
    $no_user_search_count = $schema->resultset('AlertCache')->search({ user_id => undef })->count;
    is($no_user_search_count, 3, "All alert caches have no user");
    is($schema->resultset('AlertSend')->count, 0, "Correct alert send");

    # Create a record that will not appear to the view limit user (only to the
    # unrestricted users). Total one new AlertCache (for the same alert shared
    # by both unrestricted users) and 2 new AlertSend (one for each alert for
    # both unrestricted users).
    $record = GADS::Record->new(
        user   => $user_normal1,
        layout => $layout,
        schema => $schema,
    );
    $record->initialise;
    $record->fields->{$string1->id}->set_value("Foo3");
    $record->fields->{$columns->{date1}->id}->set_value("2014-10-10");
    $record->write;

    # There are now a total of 4 records matching the date filter 2014-10-10
    # (only 2 of which are visible to the 2 restricted users).
    # As such, there is one extra alert cache for the single record for both
    # unrestricted users (with shared alert).
    is($schema->resultset('AlertCache')->count, 6, "Correct alert cache");
    # As before, there should still be the 2 restricted user alert caches, so
    # that's 4 for no specific user (the unrestricted users).
    $no_user_search_count = $schema->resultset('AlertCache')->search({ user_id => undef })->count;
    is($no_user_search_count, 4, "All alert caches have no user");
    # For the record created above, there are 2 alerts sends for the 2
    # unrestricted users.
    is($schema->resultset('AlertSend')->count, 2, "Correct alert send");
    $schema->resultset('AlertSend')->delete;

    # And now a record that will appear to one of the restricted users. It will
    # also appear to the same 2 unrestricted users as above.
    $record = GADS::Record->new(
        user   => $user_normal1,
        layout => $layout,
        schema => $schema,
    );
    $record->initialise;
    $record->fields->{$string1->id}->set_value("Foo");
    $record->fields->{$columns->{date1}->id}->set_value("2014-10-10");
    $record->write;
    my $created_id = $record->current_id;

    # There are now a total of 5 records matching the date filter 2014-10-10
    # (3 of which are visible to the 2 restricted users).
    # The 2 additional alert caches are the common one for the unrestricted
    # users, and one for the restricted user.
    is($schema->resultset('AlertCache')->count, 8, "Correct alert cache");
    # The no-user alert cache has increased by one from the previous test.
    $no_user_search_count = $schema->resultset('AlertCache')->search({ user_id => undef })->count;
    is($no_user_search_count, 5, "All alert caches have no user");
    # There are 2 alerts sent for both unrestricted users, and one for the
    # restricted user.
    is($schema->resultset('AlertSend')->count, 3, "Correct alert send");
    $schema->resultset('AlertSend')->delete;

    # Now make a change that will remove the record we just created from the view, thus
    # alerting the same users.
    $record = GADS::Record->new(
        user   => $user_normal1,
        layout => $layout,
        schema => $schema,
    );
    $record->find_current_id($created_id);
    $record->fields->{$columns->{date1}->id}->set_value("2014-10-11");
    $record->write;

    # Alert sent to all 3 users for the record disappearing from the view that
    # all their alerts are on.
    @sends = sort { $a->alert->user_id <=> $b->alert->user_id } $schema->resultset('AlertSend')->all;
    is(@sends, 3, "Correct alert send");
    is($sends[0]->current_id, $record->current_id, "Alert sent to first alert");
    is($sends[1]->current_id, $record->current_id, "Alert sent to first alert");
    is($sends[2]->current_id, $record->current_id, "Alert sent to first alert");
    is($sends[0]->alert->user_id, $user_normal1->id, "Record removed alert sent to restricted user");
    is($sends[1]->alert->user_id, $user_normal2->id, "Record removed alert sent to unrestricted user 2");
    is($sends[2]->alert->user_id, $user_normal3->id, "Record removed alert sent to unrestricted user 3");
    # We are now back to a total of 4 records matching the date filter
    # 2014-10-10 (2 of which are visible to the 2 restricted users). So a total
    # of 6 alert caches, 4 for the unrestricted users, and one each for the 2
    # restricted users.
    is($schema->resultset('AlertCache')->count, 6, "Correct alert cache");
    $no_user_search_count = $schema->resultset('AlertCache')->search({ user_id => undef })->count;
    is($no_user_search_count, 4, "All alert caches have no user");

    # Test that the update of the alert cache works for all alerts and all
    # users. The update of the unrestricted user alerts should both effectively
    # be the same. Run them both and check that the final output is correct.
    $alert_user1->update_cache(all_users => 1);
    $alert_user2->update_cache(all_users => 1);
    $alert_user3->update_cache(all_users => 1);
    $alert_user4->update_cache(all_users => 1);
    # With the records created as a result of the above tests, there should be
    # the same alert caches as in the previous test. That is, 4 alert caches
    # for the 4 records that can be seen by the unrestricted users, plus one
    # each for each of the 2 restricted users.
    is($schema->resultset('AlertCache')->count, 6, "Correct alert cache");
    $no_user_search_count = $schema->resultset('AlertCache')->search({ user_id => undef })->count;
    is($no_user_search_count, 4, "All alert caches have no user");
}

done_testing();
