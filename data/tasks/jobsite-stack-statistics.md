# jobsite : stack statistics from the postings, and the zenki they suggest

status : brief, not dispatched [ owner 2026-11-20 ]

## idea

the stored postings are a free market survey : which tools are used in practice next to
linux, per category and over time. it answers which skill gaps matter [ weighted by how
many fitting postings name them ] and which management \ monitoring zenki to build first
-- the most named tools are where own tooling also counts as shown experience.

## first sample [ 2026-11-20, plain word count, all statuses ]

939 postings, 154 name linux. within those 154 :

    azure 33 %   windows 30 %   kubernetes 29 %   python 26 %   terraform 21 %
    docker 16 %  ansible 14 %   vmware 9 %        bash 9 %      aws 8 %
    grafana 7 %  gitlab 7 %     go 6 %            openshift 5 % helm 4 %

azure far ahead of aws ; windows next to linux in a third [ mixed environments ] ;
terraform and ansible both strong [ terraform ahead ]. a mention is not a requirement,
and trash \ off-topic postings are counted too -- stage 1 fixes both.

## stages

1. `jobsite.stack-stats [category] [status]` : a term list in p7 config style
   [ tool -> aliases, e.g. `k8s` `kubectl` -> kubernetes ] ; counts per posting
   [ once per posting ], base = postings that name linux, by category and status ;
   requirement vs mention : weight a hit inside the profile \ requirements section higher
   than one in the company intro
2. over time : counts per scan month from fetched_at ; rising \ falling tools ; the
   security share the jobsite zenka already noticed rising is one curve of this
3. co-occurrence : which tools appear together [ kubernetes + helm + gitlab ci ] -- the
   typical stacks per category
4. own gaps : the owner's skills as a list ; per gap the share of fitting postings
   [ score >= threshold ] naming it -> an ordered learning \ tooling list
5. later : the pattern engine proposes new terms it sees often that are not in the list
   [ owner confirms ], instead of a hand-kept list only

## the zenki it suggests

- kubernetes : a zenka reading cluster state through the api [ pods, rollouts, events ]
  and reporting symptoms, not raw alerts [ 'signal not noise' ] ;
  rollout \ rollback watch
- monitoring : grafana \ prometheus as outputs of the existing zenki metrics, not a
  replacement for them
- terraform \ ansible : driving runs and reading their state \ diffs as events
  [ plan -> apply as a two-step, failure-first ]

## rules

- read-only over the job store ; results as a command reply \ report, no new store
- p7 config style for the term list, no json ; internal checksums BMW \ AMOS
- no personal data in repo files : the owner's skill list lives outside the checkout

## done [ 2026-12-02 ]

files :

- `src/jobsite.stats.cmd.stack-stats` : `jobsite.stack-stats [category] [status]`
- `src/jobsite.stats.terms` : configured canonical terms and aliases
- `src/jobsite.stats.matches` : once-per-posting matching, requirement weight 3,
  other mention weight 1
- `src/jobsite.stats.collect` : read-only overall, category and fetched-month totals
- `src/jobsite.stats.format` : native text report with counts, shares and weights
- `cfg/zenki/jobsite/zenka.v7` : term list and cube command grant
- `cfg/zenki/jobsite/subroutines.load-early` : regenerated for jobsite
- `bin/dev/tests/jobsite-stats-test.pl` : synthetic posting coverage

test results :

- `bin/format-code -c` on all five new src files and the test : clean, syntax valid
- `perl bin/dev/tests/jobsite-stats-test.pl` : 12 passed, 0 failed

live check needed :

- after the next normal deployment \ reload, confirm `jobsite.commands` lists
  `stack-stats`, then run `jobsite.stack-stats`, a category \ status filter, and a
  status containing compressed trash records against the real store ; no zenka was
  started, restarted or reloaded for this working-tree-only task

#,,.,,.,,,,..,,,,,,..,,,,,,..,.,,,...,.,.,.,.,..,,...,...,..,,...,,,,,,,,,...,
#AF2VOQJZBXQLQPFCLLPAWYJFDXDK3EDKZEP3A67AZF3C22P2QM3OKEPXYTVPQO5MJKZGZAEOCK5J6
#\\\|CGXPJ52IMHWAVNTUDLRUOSXEO5IX7EXDXTRNO7ICYERD2TFVO3J \ / AMOS7 \ YOURUM ::
#\[7]R6FEXBFCOK33LAZTP5F7GQMN4BVI7YPBESML5P63KNJHD2TV7OCI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::
