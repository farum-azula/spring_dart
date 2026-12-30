// The controller of the tests of `@Valid()`: written by the generator into
// spring_gen/validated_app/validated_app.spring.dart.
import 'package:spring_boot_starter_web/spring_boot_starter_web.dart';

import '../spring_gen/validated_app/validated_app.spring.dart';

@ComponentScan()
final BeanModule validatedTestBeans = $validatedTestBeans;

@Introspected()
class const NewOrder({@NotBlank() required final String item});

@RestController()
class OrderController {
  @PostMapping('/orders')
  String order(@RequestBody() @Valid() NewOrder order) => order.item;

  @PostMapping('/orders/all')
  String orders(@RequestBody() @Valid() List<NewOrder> orders) =>
      '${orders.length}';
}
