package GADS::Role::Presentation::Datum::Rag;

use Moo::Role;

sub presentation {
    my $self = shift;

    my $base = $self->presentation_base;
    my $parent = $self->layout;

    delete $base->{value};

    $base->{grade} = $self->as_grade;

    for my $h ($parent->enabled_rags) {
        for my $r (@$h) {
            next unless $r->rag eq $base->{grade};
            $base->{description} = $r->description;
            last;
        }
    }

    return $base;
}

1;
