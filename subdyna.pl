#!/usr/bin/perl

use warnings;
use strict;
use Data::Dumper;
use Getopt::Std;


my %command_line_options;

## Defaults
my $type              = "mpp";
my $version           = "mpp971d611";
my $restart_file      = "";
my $edit_command_line = "";
my $ready_to_run      = 0;
my $memory            = "350000000";
my $default_queue     = "workq";
my $cpu_bind          = "1";
my $intfor            = "";

my %available_versions = (
    ls971d611  => "/usr/local/bin/ls-dyna_d_smp_R6_1_1_x64_redhat57_ifort101.exe",
    ls971s611  => "/usr/local/bin/ls-dyna_s_smp_R6_1_1_x64_redhat57_ifort101.exe",
    mpp971d611 => "/usr/local/bin/ls-dyna_mpp_d_r6_1_1_79036_x64_redhat54_ifort101_sse2_platformmpi.exe",
    mpp971s611 => "/usr/local/bin/ls-dyna_mpp_s_r6_1_1_79036_x64_redhat54_ifort101_sse2_platformmpi.exe",
);

my $max_cpus = 48;

getopts('c:n:', \%command_line_options);

my $input_file  = $command_line_options{n} || select_input_file("k*");
my $cpus_to_use = $command_line_options{c} || 12;

while(!$ready_to_run) {

    display_status();
    my $input = <STDIN>;
    chomp $input;
    $input = lc $input;
    if($input =~ /^g/i) {
        if($input_file and $cpus_to_use and $version) {
            launch_job();
        }
        else {
            print "You need to specify at least an input file, the number of CPUs, and the version.\n";
            print "Press [ENTER] to continue.\n";
            my $foo = <STDIN>;
        }
       
    }
    elsif($input =~ /^v/i) {
        $version = select_version();
        $type = set_type();
    }
    elsif($input =~ /^cp/i) {
        $cpus_to_use = select_cpu_count();
    }
    elsif($input =~ /^i/i) {
        $intfor = $intfor ? "" : 1;
    }
    elsif($input =~ /^b/i) {
        $cpu_bind = $cpu_bind ? "" : 1;
    }
    elsif($input =~ /^m/i) {
        $memory = select_memory();
    }
    elsif($input =~ /^cm/i) {
        $edit_command_line = $edit_command_line ? "" : "True";
    }
    elsif($input =~ /^(exit|quit)/i) {
        exit(0);
    }
}

#Create the script to submit to PBS.
sub launch_job {
    (my $job_name = $input_file) =~ s/\.k.*$//i;
    my $pbs_job_name = $job_name;
    $pbs_job_name =~ s/[^a-zA-Z0-9_]//g;
    $pbs_job_name = substr($pbs_job_name, -14);

    my $launch_filename = $job_name . ".qsub";
    open(my $fh, ">", $launch_filename)
        or die "Unable to open $launch_filename: $!\n";
    
    my $cpu_line = "#PBS -l select=$cpus_to_use:ncpus=1\n";

    my $mpirun_options = "";

    if ($type =~ m/mpp/){
    $mpirun_options = "mpirun -np $cpus_to_use -prot -v -hostfile \$TEMP_HOSTFILE";
        if($cpu_bind) {
            $mpirun_options .= ' -cpu_bind="rank,v" ';
        }
    } elsif ($type =~ m/smp/){
        $mpirun_options = "";
    }

    my $additional_options = "" ;
    if($intfor) {
        $additional_options .= " s=intfor ";
    }


    my $prog_to_run = $available_versions{$version};

    my $dyna_jobid = $input_file;
    $dyna_jobid =~ s/\.k(ey)?$//;

    print $fh <<"EOSCRIPT";
#!/bin/bash
#
#PBS -N $pbs_job_name
#PBS -q $default_queue
# #PBS -o /scratch/\$PBS_JOBID/$job_name.o\$\{PBS_JOBID\}
# #PBS -e /scratch/\$PBS_JOBID/$job_name.e\$\{PBS_JOBID\}
$cpu_line
#PBS -v MPI_REMSH=/usr/bin/ssh
### Set CWD
cd \$PBS_O_WORKDIR

ORIGINAL_PBS_WORKDIR=\$PBS_O_WORKDIR

#Disable LSTC internal license client (jobs queueing for an hour for no reason)

export PATH=\$PATH:/usr/local/bin
export LSTC_INTERNAL_CLIENT=off

TEMP_HOSTFILE="\${PBS_JOBID}.hosts"
#seems to need sorting
cat \$PBS_NODEFILE | sort -n > \$TEMP_HOSTFILE

$mpirun_options $prog_to_run JOBID=$dyna_jobid i=$input_file ncpus=$cpus_to_use memory=$memory $additional_options > $job_name.\$\{PBS_JOBID\}.standard_out.txt 2> $job_name.\$\{PBS_JOBID\}.standard_error.txt


EOSCRIPT
     
    close($fh);

    #Edit the script if requested, use $EDITOR if possible, scite otherwise.
    if($edit_command_line) {
        if($ENV{EDITOR}) {
            system($ENV{EDITOR}, $launch_filename);
        }
        else {
            system("scite", $launch_filename);
        }
    }

    #Submit the job to PBS
    chmod 0775, $launch_filename;
    system("qsub", $launch_filename);
    exit();
}


sub display_status {
    system('clear');
    no warnings "uninitialized";
    print <<EOMESSAGE;

LS-DYNA Job Submission: 2009-01-07

Submission Status:

Job Name                (nam): $input_file
Type                    (typ): $type    
Version                 (ver): $version
Number of CPUs          (cpu): $cpus_to_use
Use CPU binding         (bin): $cpu_bind
Write Int Forces file   (int): $intfor
Memory                  (mem): $memory
Edit DYNA Command Line  (cmd): $edit_command_line

* To edit the job options, enter one of the following:
  "job", "typ", "ver", "cpu", "mem",
* Enter "go" to submit the job. "exit" will exit.
EOMESSAGE
}

sub select_input_file {
    my $extension = shift;
    system('clear');
    print "\n\n\n\nPlease select the appropriate file from the list below\n";
    my @input_files = (<*.$extension>);

    if(scalar (@input_files) == 0) {
        print "\nNo files with an extension of $extension found. Press [ENTER] to continue.\n";
        my $foo = <STDIN>;
        return undef;
    } elsif(scalar (@input_files) == 1) {
        print "\nAutomatically selecting " . $input_files[0] . ". Press [ENTER] to continue.\n";
        my $foo = <STDIN>;
        return($input_files[0]);
    }
    #Show a list of available files
    for(my $i=0 ; $i <= $#input_files ; $i++) {
        my $t = $i+1;
        print "$t) " . $input_files[$i] . "\n";
    }

    print "\n";
    my $selected_input_file;
    until ($selected_input_file) {
        my $user_input = <STDIN>;
        chomp $user_input;
        $user_input =~ s/\D*//g; # Numbers only, pleases
        if(length($user_input) and $user_input >= 1 and $user_input <= $#input_files+1) {
            my $index = $user_input - 1;
            $selected_input_file = $input_files[$index];
        }
        else {
            warn "Please select a number between 1 and $#input_files\n";
        }
    }
    return $selected_input_file;
}

sub set_type {
system('clear');
my $selected_type;
if($version =~ m/^ls/) {
       $selected_type = "smp";}
       elsif($version =~ m/^mp/) {
       $selected_type = "mpp";}
       else {$selected_type = "test";}
return $selected_type;
}


sub select_version {
    system('clear');
    print "\n\n\n\nPlease select the required version\n";
    print "Available versions: ", join(", ", sort keys %available_versions), "\n";
    my $selected_version;
    until ($selected_version) {
        my $user_input = <STDIN>;
        chomp $user_input;
        #$user_input =~ s/\D*//g; # Numbers only, pleases

        if(exists($available_versions{$user_input})) {
            $selected_version = $user_input
        }
        else {
            warn "Please select a version from the list\n";
        }
    }
    return $selected_version;
}

sub select_cpu_count {
    system('clear');
    print "\n\n\n\nPlease select the required number of CPUs (1-$max_cpus)\n";
    my $selected_count;
    until ($selected_count) {
        my $user_input = <STDIN>;
        chomp $user_input;
        $user_input =~ s/\D*//g; # Numbers only, pleases

        if($user_input and 1 <= $user_input and $user_input <= $max_cpus) {
            $selected_count = $user_input
        }
        else {
            warn "Please select a valid number between 1 and $max_cpus \n";
        }
    }
    return $selected_count;
}

sub select_memory {
    system('clear');
    print "\n\n\n\nPlease enter the required value of the memory variable\n";
    my $selected_number;
    until ($selected_number) {
        my $user_input = <STDIN>;
        chomp $user_input;
        $user_input =~ s/\D*//g; # Numbers only, pleases

        if($user_input and 1 <= $user_input) {
            $selected_number = $user_input
        }
        else {
            warn "Please enter a valid number\n";
        }
    }
    return $selected_number;
}
