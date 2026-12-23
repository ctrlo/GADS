=pod
GADS - Globally Accessible Data Store
Copyright (C) 2014 Ctrl O Ltd

This program is free software: you can redistribute it and/or modify
it under the terms of the GNU Affero General Public License as
published by the Free Software Foundation, either version 3 of the
License, or (at your option) any later version.

This program is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
GNU Affero General Public License for more details.

You should have received a copy of the GNU Affero General Public License
along with this program.  If not, see <http://www.gnu.org/licenses/>.
=cut

package GADS::Alert;

use GADS::Views;
use Log::Report 'linkspace';
use Scalar::Util qw(looks_like_number);

use Moo;
use MooX::Types::MooseLike::Base qw(Int);
use namespace::clean;

has layout => (
    is       => 'rw',
    required => 1,
);

has schema => (
    is       => 'rw',
    required => 1,
);

has user => (
    is       => 'rw',
    required => 1,
);

has id => (
    is      => 'rwp',
    isa     => Int,
    lazy    => 1,
    builder => sub {
        my $self = shift;
        my ($alert) = $self->schema->resultset('Alert')->search({
            view_id => $self->view_id,
            user_id => $self->user->id,
        });
        $alert->id;
    },
);

has frequency => (
    is  => 'rw',
    isa => sub {
        my $frequency = shift;
        if (looks_like_number $frequency)
        {
            error __x "Frequency value of {frequency} is invalid", frequency => $frequency
                unless $frequency == 0 || $frequency == 24;
        }
        else {
            # Will be empty string from form submission
            error __x "Frequency value of {frequency} is invalid", frequency => $frequency
                if $frequency;
        }
    },
    coerce => sub {
        # Will be empty string from form submission
        $_[0] || $_[0] =~ /0/ ? $_[0] : undef;
    },
);

has view_id => (
    is      => 'rw',
    isa     => Int,
    trigger => sub {
        my ($self, $view_id) = @_;
        # Check that user has access to this view (borks on no access)
        my $view    = GADS::View->new(
            user        => $self->user,
            id          => $view_id,
            schema      => $self->schema,
            layout      => $self->layout,
            instance_id => $self->layout->instance_id,
        );
    },
);

has all => (
    is      => 'rw',
    lazy    => 1,
    builder => sub {
        my $self = shift;

        my @alerts_rs = $self->schema->resultset('Alert')->search({
            user_id => $self->user->id,
        })->all;

        my $alerts;
        foreach my $alert (@alerts_rs)
        {
            $alerts->{$alert->view_id} = {
                id        => $alert->id,
                view_id   => $alert->view_id,
                frequency => $alert->frequency,
            };
        };
        $alerts;
    },
);

has view => (
    is      => 'lazy',
    clearer => 1,
);

sub _build_view
{   my $self = shift;
    my $views   = GADS::Views->new(
        # Current user may not have access to all fields in view,
        # permissions are managed when sending the alerts
        user        => undef,
        schema      => $self->schema,
        layout      => $self->layout,
        instance_id => $self->layout->instance_id,
    );
    $views->view($self->view_id);
}

# Update the stored cached values for this alert. For views that are common
# across multiple users (the view does not have a CURUSER filter and the user
# does not have a restricted view) then this cache will be shared across all
# users with the same alert. Otherwise, user-specific values are stored.
sub update_cache
{   my ($self, %options) = @_;

    my $guard = $self->schema->txn_scope_guard;

    my $view = $self->view;

    if (!$view->has_alerts)
    {
        $self->schema->resultset('AlertCache')->search({
            view_id => $view->id,
        })->delete;
        return;
    }

    # All the users that this alert applies to. Some may be restricted to
    # specific records and thus have a different alerting table to others.
    my @users_search = map $_->user, $self->schema->resultset('Alert')->search({
        view_id => $view->id
    }, {
        prefetch => 'user'
    })->all;

    # If the view contains a CURUSER filter or the user of the alert has a
    # limited view, then we need separate alert caches for each user that has
    # this alert.
    my @users;
    if ($view->has_curuser)
    {
        # View has CURUSER filter - always need user-specific cache
        @users = @users_search;
    }
    elsif (my @limited_users = grep $_->has_view_limit_with_curuser($self->layout), @users_search)
    {
        # Need user specific cache if any user of the alert is view-limited
        @users = @limited_users;
        my %limited_user_hash = map { $_->id => 1 } @limited_users;
        # If there are other users of this alert that are not view-restricted,
        # then also generate a normal unrestricted view of the relevant alert
        # items
        push @users, undef
            if grep !$limited_user_hash{$_->id}, @users_search;
    }
    else {
        # Normal cache
        @users = (undef);
    }

    foreach my $user (@users)
    {
        my $records = GADS::Records->new(
            # We generally want to generate a view's alert_cache without user
            # defined permissions limiting it, otherwise multiple users on a
            # single global view will have different things to alert on.
            # The only exception is when the view has a CURUSER, in which
            # case we generate them individually.
            user   => $user,
            layout => $self->layout,
            schema => $self->schema,
            view   => $view,
        );

        # User-specific view of these records?
        my $user_id = $view->has_curuser || ($user && $user->has_view_limit_with_curuser($self->layout))
            ? $user->id : undef;

        my %exists;
        # For each item in this view, see if it exists in the cache. If it doesn't,
        # create it.
        # Wrap in a LR try block so that we can disard the thousands of trace
        # messages that are generated during record retrieval, otherwise this
        # function will use a lot of memory. Only collect messages at warning
        # or higher and then report on completion.
        try {
            while (my $record = $records->single)
            {
                my $current_id = $record->current_id;
                foreach my $column (@{$view->columns})
                {
                    my $a = {
                        layout_id  => $column,
                        view_id    => $view->id,
                        current_id => $current_id,
                        user_id    => $user_id,
                    };
                    my ($a_rs) = $self->schema->resultset('AlertCache')->search($a);
                    $a_rs ||= $self->schema->resultset('AlertCache')->create($a);
                    # Keep track of all those that should be in the cache
                    $exists{$a_rs->id} = undef;
                }
            }
        } accept => 'WARNING-';
        $@->reportFatal;

        # Now iterate through all of them and delete any that shouldn't exist
        my $rs = $self->schema->resultset('AlertCache')->search({
            view_id => $view->id,
            user_id => $user_id,
        });
        while (my $existing = $rs->next)
        {
            $existing->delete unless exists $exists{$existing->id};
        }
    }

    # Also delete any non-applicable ones, that we haven't already dealt with
    # above.e.g. if the view has changed from/to one with a curuser then the
    # alert cache that user may not have been processed above but still needs
    # to be removed.
    # First all with a defined user ID (either all of them, if the search is
    # only undef, or specific ones).
    $self->schema->resultset('AlertCache')->search({
        view_id => $view->id,
        user_id => { '!=' => [ -and => map $_ ? $_->id : undef, @users ] },
    })->delete;
    # The above query will not have deleted undefined user IDs though, due to
    # the sql query generated. Now delete any undefined (unrestricted) alert
    # caches, if there is no longer a generic alert cache:
    $self->schema->resultset('AlertCache')->search({
        view_id => $view->id,
        user_id => undef,
    })->delete unless grep !defined $_, @users;

    $guard->commit;
}

sub write
{
    my $self = shift;

    error __"It is not possible to configure an alert on a view containing groups"
        if $self->view->is_group;
    # Need to clear view for it to be rebuilt once the alert has been written,
    # otherwise update_cache will think that the view does not contain an alert
    $self->clear_view;

    my ($alert) = $self->schema->resultset('Alert')->search({
        view_id => $self->view_id,
        user_id => $self->user->id,
    });

    if ($alert)
    {
        if (defined $self->frequency)
        {
            $alert->update({ frequency => $self->frequency });
        }
        else {
            my $guard = $self->schema->txn_scope_guard;

            # Any other alerts using the same view? Delete cache if not
            $self->schema->resultset('AlertCache')->search({ view_id => $alert->view_id })->delete
                unless $self->schema->resultset('Alert')->search({ view_id => $alert->view_id })->count > 1;
            # Delete any queued alerts
            $self->schema->resultset('AlertSend')->search({ alert_id => $alert->id })->delete;
            $alert->delete;

            $guard->commit;
        }
    }
    elsif (defined $self->frequency)
    {
        my $alert = $self->schema->resultset('Alert')->create({
            view_id   => $self->view_id,
            user_id   => $self->user->id,
            frequency => $self->frequency,
        });
        $self->_set_id($alert->id);
        $self->update_cache;
    }
}

1;

