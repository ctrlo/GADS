package GADS::Role::Presentation::Datum::Rag;

use Moo::Role;

sub presentation {
    my $self = shift;

    my $base = $self->presentation_base;

    delete $base->{value};

    $base->{grade} = $self->as_grade;

    my @matches = grep { $_->rag eq $base->{grade} } @{$self->layout->enabled_rags};
    $base->{description} = $matches[0]->description if @matches;

    return $base;
}

1;
